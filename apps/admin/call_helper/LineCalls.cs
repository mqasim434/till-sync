using System.Collections.Concurrent;
using System.Runtime.Versioning;
using Windows.ApplicationModel.Calls;

namespace TillSync.Calls;

/// <summary>Windows 11: caller number, answer, decline, hang up, mute and audio routing.</summary>
[SupportedOSPlatform("windows10.0.20348.0")]
internal sealed class LineCalls : ICallSource
{
    /// <summary>About three seconds of failed polls before a call is presumed over.</summary>
    private const int MaxMisses = 6;

    /// <summary>The audio channel opens a moment after answering, so routing may need a few tries.</summary>
    private const int RoutingTries = 10;

    private sealed class Tracked(PhoneCall call)
    {
        public PhoneCall Call = call;
        public CallSnapshot? Last;
        public int RouteToPcTries;
    }

    private readonly ConcurrentDictionary<Guid, PhoneLine> _lines = new();
    private readonly Dictionary<string, Tracked> _tracked = [];
    private readonly Action _wake;
    private PhoneLineWatcher? _watcher; // kept alive for its events
    private int _misses;

    private LineCalls(Action wake) => _wake = wake;

    public bool HasActiveCall => _tracked.Count > 0;

    public static async Task<LineCalls> CreateAsync(Action wake)
    {
        var source = new LineCalls(wake);
        var store = await PhoneCallManager.RequestStoreAsync()
            ?? throw new InvalidOperationException("Windows did not give access to phone calls.");
        var watcher = store.RequestLineWatcher();
        watcher.LineAdded += (_, e) => source.AddLine(e.LineId);
        watcher.LineUpdated += (_, e) => source.AddLine(e.LineId);
        watcher.LineRemoved += (_, e) => source._lines.TryRemove(e.LineId, out PhoneLine? _);
        watcher.Start();
        source._watcher = watcher;
        return source;
    }

    private async void AddLine(Guid id)
    {
        try
        {
            if (_lines.ContainsKey(id)) return;
            var line = await PhoneLine.FromIdAsync(id);
            if (line is null || line.Transport != PhoneLineTransport.Bluetooth) return;
            if (_lines.TryAdd(id, line)) line.LineChanged += (_, _) => _wake();
        }
        catch (Exception e)
        {
            // async void: an escaped exception would end the process.
            Output.Failed("line", e.Message);
        }
    }

    public async Task PollAsync(string transportDeviceId)
    {
        var bluetooth = _lines.Values.ToList();
        var own = bluetooth
            .Where(l => string.Equals(l.TransportDeviceId, transportDeviceId, StringComparison.OrdinalIgnoreCase))
            .ToList();
        // Ids can be formatted differently; with a single phone there is no doubt anyway.
        if (own.Count == 0 && bluetooth.Count == 1) own = bluetooth;

        var complete = own.Count > 0;
        var seen = new HashSet<string>();
        foreach (var line in own)
        {
            var result = await line.GetAllActivePhoneCallsAsync();
            if (result.OperationStatus != PhoneLineOperationStatus.Succeeded)
            {
                complete = false;
                continue;
            }
            foreach (var call in result.AllActivePhoneCalls)
            {
                if (call.Status is PhoneCallStatus.Ended or PhoneCallStatus.Lost) continue;
                seen.Add(call.CallId);
                try
                {
                    await UpdateAsync(call);
                }
                catch (Exception)
                {
                    // The call can end between listing and reading it; the next poll settles it.
                }
            }
        }

        _misses = complete ? 0 : _misses + 1;
        if (!complete && _misses < MaxMisses) return;
        foreach (var id in _tracked.Keys.Where(id => !seen.Contains(id)).ToList())
        {
            if (_tracked.Remove(id, out var gone) && gone.Last is { } last)
                Output.Call(last with { State = "ended" });
        }
    }

    private async Task UpdateAsync(PhoneCall call)
    {
        if (!_tracked.TryGetValue(call.CallId, out var tracked))
        {
            _tracked[call.CallId] = tracked = new Tracked(call);
            call.StatusChanged += (_, _) => _wake();
        }

        if (tracked.RouteToPcTries > 0 && call.Status == PhoneCallStatus.Talking)
        {
            tracked.RouteToPcTries--;
            if (call.AudioDevice == PhoneCallAudioDevice.LocalDevice
                || await call.ChangeAudioDeviceAsync(PhoneCallAudioDevice.LocalDevice)
                    == PhoneCallOperationStatus.Succeeded)
            {
                tracked.RouteToPcTries = 0;
            }
            else if (tracked.RouteToPcTries == 0)
            {
                Output.Failed("audio_pc", "The call is connected, but its sound stayed on the phone.");
            }
        }

        var info = await call.GetPhoneCallInfoAsync();
        var snapshot = new CallSnapshot(
            call.CallId,
            call.Status switch
            {
                PhoneCallStatus.Incoming => "incoming",
                PhoneCallStatus.Dialing => "dialing",
                PhoneCallStatus.Held => "held",
                _ => "talking",
            },
            info?.CallDirection switch
            {
                PhoneCallDirection.Incoming => "incoming",
                PhoneCallDirection.Outgoing => "outgoing",
                _ => "unknown",
            },
            string.IsNullOrWhiteSpace(info?.PhoneNumber) ? null : info.PhoneNumber,
            string.IsNullOrWhiteSpace(info?.DisplayName) ? null : info.DisplayName,
            call.IsMuted,
            call.AudioDevice switch
            {
                PhoneCallAudioDevice.LocalDevice => "pc",
                PhoneCallAudioDevice.RemoteDevice => "phone",
                _ => "unknown",
            });
        if (snapshot == tracked.Last) return;
        tracked.Last = snapshot;
        Output.Call(snapshot);
    }

    public async Task<string?> RunAsync(Command command)
    {
        if (command.Id is null || !_tracked.TryGetValue(command.Id, out var tracked))
            return "That call has already ended.";
        var call = tracked.Call;
        PhoneCallOperationStatus status;
        switch (command.Cmd)
        {
            case "answer":
                status = await call.AcceptIncomingAsync();
                if (status == PhoneCallOperationStatus.Succeeded) tracked.RouteToPcTries = RoutingTries;
                break;
            case "decline":
                status = await call.RejectIncomingAsync();
                break;
            case "end":
                status = await call.EndAsync();
                break;
            case "mute":
                status = await call.MuteAsync();
                break;
            case "unmute":
                status = await call.UnmuteAsync();
                break;
            case "audio_pc":
                status = await call.ChangeAudioDeviceAsync(PhoneCallAudioDevice.LocalDevice);
                break;
            case "audio_phone":
                status = await call.ChangeAudioDeviceAsync(PhoneCallAudioDevice.RemoteDevice);
                break;
            default:
                return $"Unknown command {command.Cmd}.";
        }
        return status == PhoneCallOperationStatus.Succeeded ? null : $"Windows reported: {status}.";
    }
}
