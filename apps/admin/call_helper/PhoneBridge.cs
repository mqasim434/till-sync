using System.Runtime.Versioning;
using System.Threading.Channels;
using Windows.ApplicationModel.Calls;
using Windows.Devices.Enumeration;
using Windows.Foundation.Metadata;

namespace TillSync.Calls;

/// <summary>
/// Makes the PC the phone's Bluetooth hands-free device and relays calls.
/// Everything runs on one loop, so no state here needs locking; Windows events
/// only wake the loop early.
/// </summary>
internal sealed class PhoneBridge(Channel<Command?> inbox)
{
    private static readonly TimeSpan Tick = TimeSpan.FromMilliseconds(500);
    private static readonly TimeSpan RetryLink = TimeSpan.FromSeconds(10);
    private static readonly TimeSpan CheckLink = TimeSpan.FromSeconds(30);

    private string? _preferredId;
    private string? _devicesKey;
    private PhoneLineTransportDevice? _transport;
    private DateTime _nextLinkCheck = DateTime.MinValue;
    private ICallSource? _calls;

    /// <summary>Call control for apps arrived after the last Windows 10 client release.</summary>
    [SupportedOSPlatformGuard("windows10.0.20348.0")]
    private static bool HasCallControl { get; } =
        OperatingSystem.IsWindowsVersionAtLeast(10, 0, 20348)
        && ApiInformation.IsMethodPresent(
            "Windows.ApplicationModel.Calls.PhoneLine", "GetAllActivePhoneCallsAsync");

    public async Task RunAsync()
    {
        Output.Hello(HasCallControl);
        Output.Status("starting");

        while (await NextAsync())
        {
            while (inbox.Reader.TryRead(out var command))
            {
                if (command is not null) await HandleAsync(command);
            }

            // Leave the link alone during a call: a reconnect could drop the audio.
            if (DateTime.UtcNow >= _nextLinkCheck && _calls?.HasActiveCall != true)
            {
                var linked = await GuardAsync("link", LinkAsync);
                _nextLinkCheck = DateTime.UtcNow + (linked ? CheckLink : RetryLink);
            }

            if (_transport is null) continue;
            await GuardAsync("calls", async () =>
            {
                _calls ??= HasCallControl
                    ? await LineCalls.CreateAsync(() => inbox.Writer.TryWrite(null))
                    : new BasicCalls();
                await _calls.PollAsync(_transport.DeviceId);
                return true;
            });
        }
    }

    /// <summary>Waits for a command, a Windows event or the next tick. False once TillSync is gone.</summary>
    private async Task<bool> NextAsync()
    {
        using var timeout = new CancellationTokenSource(Tick);
        try
        {
            return await inbox.Reader.WaitToReadAsync(timeout.Token);
        }
        catch (OperationCanceledException)
        {
            return true;
        }
    }

    private async Task HandleAsync(Command command)
    {
        switch (command.Cmd)
        {
            case "select":
                _preferredId = command.Id;
                _transport = null;
                _nextLinkCheck = DateTime.MinValue;
                break;
            case "retry":
                _nextLinkCheck = DateTime.MinValue;
                break;
            default:
                await GuardAsync(command.Cmd, async () =>
                {
                    var error = _calls is null
                        ? "The phone is not connected."
                        : await _calls.RunAsync(command);
                    if (error is not null) Output.Failed(command.Cmd, error);
                    return true;
                });
                break;
        }
    }

    private async Task<bool> LinkAsync()
    {
        var found = await DeviceInformation.FindAllAsync(
            PhoneLineTransportDevice.GetDeviceSelector(PhoneLineTransport.Bluetooth));
        var phones = found.Select(d => new PhoneDevice(d.Id, d.Name)).ToList();
        var phone = phones.FirstOrDefault(p => p.Id == _preferredId) ?? phones.FirstOrDefault();

        var key = string.Join('|', phones.Select(p => p.Id + p.Name)) + phone?.Id;
        if (key != _devicesKey)
        {
            _devicesKey = key;
            Output.Devices(phones, phone?.Id);
        }
        if (phone is null)
        {
            _transport = null;
            Output.Status("no_phone");
            return false;
        }

        if (_transport?.DeviceId != phone.Id) _transport = PhoneLineTransportDevice.FromId(phone.Id);
        if (_transport is null)
        {
            Output.Status("no_phone");
            return false;
        }

        // Windows requires the access request before RegisterApp.
        var access = await _transport.RequestAccessAsync();
        if (access != DeviceAccessStatus.Allowed)
        {
            Output.Status("denied", phone.Name, access.ToString());
            return false;
        }

        if (!_transport.IsRegistered()) _transport.RegisterApp();
        // RegisterApp reports nothing when Windows refuses, e.g. because phone
        // calls are switched off under Privacy or another app owns the phone.
        if (!_transport.IsRegistered())
        {
            Output.Status("not_registered", phone.Name);
            return false;
        }

        var connected = await _transport.ConnectAsync();
        Output.Status(connected ? "connected" : "disconnected", phone.Name);
        return connected;
    }

    /// <summary>A Windows failure is reported and retried; it must not end the helper.</summary>
    private static async Task<bool> GuardAsync(string what, Func<Task<bool>> action)
    {
        try
        {
            return await action();
        }
        catch (Exception e)
        {
            var detail = $"{e.Message.Trim()} (0x{e.HResult:X8})";
            if (what is "link" or "calls") Output.Status("error", detail: $"{what}: {detail}");
            else Output.Failed(what, detail);
            return false;
        }
    }
}

/// <summary>Where call information comes from; Windows 11 offers much more than Windows 10.</summary>
internal interface ICallSource
{
    bool HasActiveCall { get; }

    Task PollAsync(string transportDeviceId);

    /// <summary>Runs a call command. Returns a message when it did not work.</summary>
    Task<string?> RunAsync(Command command);
}
