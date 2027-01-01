using System.Text;
using System.Threading.Channels;
using TillSync.Calls;

// TillSync starts this helper through its app execution alias and talks to it in
// JSON lines over stdin/stdout. Windows itself may also launch it when a call
// arrives (the phoneCallActivation extension); there is nobody to talk to then.
if (!args.Contains("--tillsync")) return 0;

Console.InputEncoding = new UTF8Encoding(false);
Console.OutputEncoding = new UTF8Encoding(false);

// One phone can only have one owner. After a quick TillSync restart the previous
// helper may need a moment to notice that its stdin closed.
using var single = new Mutex(false, "TillSync.CallHelper");
try
{
    if (!single.WaitOne(TimeSpan.FromSeconds(5)))
    {
        Output.Status("busy", detail: "Another TillSync window is already handling phone calls.");
        return 2;
    }
}
catch (AbandonedMutexException)
{
    // The previous helper was killed; the mutex is ours now.
}

var inbox = Channel.CreateUnbounded<Command?>(new UnboundedChannelOptions { SingleReader = true });
var reader = new Thread(() =>
{
    while (Console.In.ReadLine() is { } line)
    {
        if (Command.Parse(line) is { } command) inbox.Writer.TryWrite(command);
    }
    inbox.Writer.TryComplete(); // TillSync closed or crashed: release the phone and exit.
})
{ IsBackground = true };
reader.Start();

await new PhoneBridge(inbox).RunAsync();
// The mutex belongs to the main thread, which an await may have left; exiting frees it.
return 0;
