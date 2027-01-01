using System.Text.Json;
using System.Text.Json.Serialization;

namespace TillSync.Calls;

/// <summary>A line from TillSync, e.g. {"cmd":"answer","id":"…"}.</summary>
internal sealed record Command(string Cmd, string? Id)
{
    public static Command? Parse(string line)
    {
        try
        {
            using var doc = JsonDocument.Parse(line);
            var root = doc.RootElement;
            var cmd = root.GetProperty("cmd").GetString();
            if (cmd is null) return null;
            return new Command(cmd, root.TryGetProperty("id", out var id) ? id.GetString() : null);
        }
        catch (Exception e) when (e is JsonException or KeyNotFoundException or InvalidOperationException)
        {
            return null;
        }
    }
}

/// <summary>What TillSync needs to know about one call. Sent again whenever it changes.</summary>
internal sealed record CallSnapshot(
    string Id,
    string State, // incoming, dialing, talking, held, ended
    string Direction, // incoming, outgoing, unknown
    string? Number,
    string? Name,
    bool Muted,
    string Audio); // pc, phone, unknown

internal sealed record PhoneDevice(string Id, string Name);

internal static class Output
{
    private static readonly JsonSerializerOptions Options = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    private static string? _lastStatus;

    public static void Hello(bool callControl) =>
        Write(new { Type = "hello", CallControl = callControl, Build = Environment.OSVersion.Version.Build });

    /// <summary>Connection state; repeats are dropped so the retry loop stays quiet.</summary>
    public static void Status(string state, string? phone = null, string? detail = null)
    {
        var key = $"{state}|{phone}|{detail}";
        if (key == _lastStatus) return;
        _lastStatus = key;
        Write(new { Type = "status", State = state, Phone = phone, Detail = detail });
    }

    public static void Devices(IEnumerable<PhoneDevice> devices, string? selected) =>
        Write(new { Type = "devices", Devices = devices, Selected = selected });

    public static void Call(CallSnapshot c) =>
        Write(new { Type = "call", c.Id, c.State, c.Direction, c.Number, c.Name, c.Muted, c.Audio });

    public static void Failed(string cmd, string detail) =>
        Write(new { Type = "failed", Cmd = cmd, Detail = detail });

    private static void Write(object message)
    {
        try
        {
            lock (Options)
            {
                Console.Out.WriteLine(JsonSerializer.Serialize(message, Options));
                Console.Out.Flush();
            }
        }
        catch (IOException)
        {
            // TillSync is gone; the closed stdin ends the helper.
        }
    }
}
