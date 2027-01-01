using Windows.ApplicationModel.Calls;

namespace TillSync.Calls;

/// <summary>
/// Windows 10 has no call control for apps and does not reveal the number. It can
/// still carry the sound of a call answered on the phone, and tell that a call is
/// ringing or running, so TillSync can ask for the customer afterwards.
/// </summary>
internal sealed class BasicCalls : ICallSource
{
    private CallSnapshot? _last;

    public bool HasActiveCall => _last is not null;

    public Task PollAsync(string transportDeviceId)
    {
        var state = PhoneCallManager.IsCallActive ? "talking"
            : PhoneCallManager.IsCallIncoming ? "incoming"
            : null;
        if (state is null)
        {
            if (_last is not null) Output.Call(_last with { State = "ended" });
            _last = null;
        }
        else if (_last?.State != state)
        {
            // An outgoing call never rings first, so its direction stays unknown.
            _last = _last is null
                ? new CallSnapshot(Guid.NewGuid().ToString(), state,
                    state == "incoming" ? "incoming" : "unknown", null, null, false, "unknown")
                : _last with { State = state };
            Output.Call(_last);
        }
        return Task.CompletedTask;
    }

    public Task<string?> RunAsync(Command command) =>
        Task.FromResult<string?>("Windows 10 cannot control calls. Use the phone instead.");
}
