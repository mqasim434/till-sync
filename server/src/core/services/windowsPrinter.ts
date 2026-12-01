import { execFile } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { promisify } from 'node:util';

const execFileAsync = promisify(execFile);

export type WindowsPrinterInfo = {
  name: string;
  isDefault: boolean;
};

let cachedPrinters: WindowsPrinterInfo[] | undefined;

const VIRTUAL_PRINTERS = [
  'microsoft print to pdf',
  'onenote',
  'fax',
  'anydesk',
  'xps document writer',
  'send to onenote',
];

function isVirtualPrinter(name: string): boolean {
  const lower = name.toLowerCase();
  return VIRTUAL_PRINTERS.some((v) => lower.includes(v));
}

function looksLikePosPrinter(name: string): boolean {
  const lower = name.toLowerCase();
  return /pos|thermal|receipt|epson|star|bixolon|xp-|rongta|gprinter|citizen/.test(lower);
}

/** Refreshable list of installed Windows printers. */
export async function listWindowsPrinters(): Promise<WindowsPrinterInfo[]> {
  if (process.platform !== 'win32') return [];
  if (cachedPrinters) return cachedPrinters;
  try {
    const { stdout } = await execFileAsync(
      'powershell.exe',
      [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        "Get-CimInstance Win32_Printer | Select-Object Name,Default | ConvertTo-Json -Compress",
      ],
      { windowsHide: true, timeout: 12000 },
    );
    const raw = stdout.trim();
    if (!raw) {
      cachedPrinters = [];
      return cachedPrinters;
    }
    const parsed = JSON.parse(raw) as
      | { Name?: string; Default?: boolean }
      | Array<{ Name?: string; Default?: boolean }>;
    const rows = Array.isArray(parsed) ? parsed : [parsed];
    cachedPrinters = rows
      .map((r) => ({
        name: String(r.Name ?? '').trim(),
        isDefault: Boolean(r.Default),
      }))
      .filter((p) => p.name.length > 0);
  } catch (err) {
    console.warn('[print] could not list printers:', err);
    cachedPrinters = [];
  }
  return cachedPrinters;
}

export function clearPrinterCache(): void {
  cachedPrinters = undefined;
}

/**
 * Pick the printer TillSync should use.
 * Prefer explicit setting → POS/thermal match → Windows default (if not virtual).
 */
export async function resolveThermalPrinterName(preferred?: string | null): Promise<string> {
  const printers = await listWindowsPrinters();
  if (printers.length === 0) {
    throw new Error('No Windows printers found. Install the POS printer driver first.');
  }

  const preferredName = preferred?.trim();
  if (preferredName) {
    const match = printers.find((p) => p.name.toLowerCase() === preferredName.toLowerCase());
    if (match) return match.name;
    throw new Error(
      `Configured printer "${preferredName}" was not found. Available: ${printers.map((p) => p.name).join(', ')}`,
    );
  }

  const pos = printers.find((p) => looksLikePosPrinter(p.name) && !isVirtualPrinter(p.name));
  if (pos) return pos.name;

  const def = printers.find((p) => p.isDefault);
  if (def && !isVirtualPrinter(def.name)) return def.name;

  const anyReal = printers.find((p) => !isVirtualPrinter(p.name));
  if (anyReal) return anyReal.name;

  throw new Error(
    `No thermal printer found. Windows default is "${def?.name ?? 'none'}". Set POS-80 as default, or set the printer name in TillSync Settings.`,
  );
}

/** @deprecated use resolveThermalPrinterName */
export async function getDefaultPrinterName(): Promise<string | null> {
  try {
    return await resolveThermalPrinterName(null);
  } catch {
    return null;
  }
}

export function clearDefaultPrinterCache(): void {
  clearPrinterCache();
}

function psLiteral(value: string): string {
  return `'${value.replace(/'/g, "''")}'`;
}

/** Send RAW ESC/POS bytes to a Windows printer via winspool. */
export async function printRawToWindowsPrinter(printerName: string, data: Buffer): Promise<void> {
  const tmp = path.join(
    os.tmpdir(),
    `tillsync-${Date.now()}-${Math.random().toString(16).slice(2)}.raw`,
  );
  fs.writeFileSync(tmp, data);
  // Use a unique C# type name each run so Add-Type never collides in a reused session.
  const typeName = `TillSyncRawPrint_${Date.now().toString(16)}`;
  const script = `
$ErrorActionPreference = 'Stop'
$printerName = ${psLiteral(printerName)}
$filePath = ${psLiteral(tmp)}
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class ${typeName} {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public class DOCINFO {
    [MarshalAs(UnmanagedType.LPWStr)] public string pDocName;
    [MarshalAs(UnmanagedType.LPWStr)] public string pOutputFile;
    [MarshalAs(UnmanagedType.LPWStr)] public string pDatatype;
  }
  [DllImport("winspool.Drv", EntryPoint = "OpenPrinterW", SetLastError = true, CharSet = CharSet.Unicode)]
  public static extern bool OpenPrinter(string src, out IntPtr hPrinter, IntPtr pd);
  [DllImport("winspool.Drv", EntryPoint = "ClosePrinter", SetLastError = true)]
  public static extern bool ClosePrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint = "StartDocPrinterW", SetLastError = true, CharSet = CharSet.Unicode)]
  public static extern int StartDocPrinter(IntPtr hPrinter, int level, [In] DOCINFO di);
  [DllImport("winspool.Drv", EntryPoint = "EndDocPrinter", SetLastError = true)]
  public static extern bool EndDocPrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint = "StartPagePrinter", SetLastError = true)]
  public static extern bool StartPagePrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint = "EndPagePrinter", SetLastError = true)]
  public static extern bool EndPagePrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint = "WritePrinter", SetLastError = true)]
  public static extern bool WritePrinter(IntPtr hPrinter, IntPtr pBytes, int dwCount, out int dwWritten);
  public static void Send(string printer, byte[] bytes) {
    IntPtr hPrinter;
    if (!OpenPrinter(printer, out hPrinter, IntPtr.Zero))
      throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "OpenPrinter failed for: " + printer);
    var di = new DOCINFO();
    di.pDocName = "TillSync";
    di.pDatatype = "RAW";
    if (StartDocPrinter(hPrinter, 1, di) == 0) {
      ClosePrinter(hPrinter);
      throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "StartDocPrinter RAW failed for: " + printer);
    }
    StartPagePrinter(hPrinter);
    IntPtr p = Marshal.AllocHGlobal(bytes.Length);
    try {
      Marshal.Copy(bytes, 0, p, bytes.Length);
      int written;
      if (!WritePrinter(hPrinter, p, bytes.Length, out written))
        throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "WritePrinter failed");
    } finally {
      Marshal.FreeHGlobal(p);
    }
    EndPagePrinter(hPrinter);
    EndDocPrinter(hPrinter);
    ClosePrinter(hPrinter);
  }
}
"@
try {
  [${typeName}]::Send($printerName, [System.IO.File]::ReadAllBytes($filePath))
} finally {
  Remove-Item -LiteralPath $filePath -Force -ErrorAction SilentlyContinue
}
`;
  try {
    const { stderr } = await execFileAsync(
      'powershell.exe',
      ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', script],
      { windowsHide: true, timeout: 60000, maxBuffer: 2 * 1024 * 1024 },
    );
    if (stderr && stderr.trim()) {
      console.warn('[print] powershell stderr:', stderr.trim());
    }
  } catch (err) {
    try {
      fs.unlinkSync(tmp);
    } catch {
      /* ignore */
    }
    const message = err instanceof Error ? err.message : String(err);
    throw new Error(`Windows RAW print to "${printerName}" failed: ${message}`);
  }
}

/**
 * Driver object expected by node-thermal-printer when interface is `printer:…`.
 * Must implement getPrinter / getPrinters / printDirect (isPrinterConnected uses getPrinter).
 */
export function createWindowsThermalDriver(defaultPrinterName: string) {
  const printerRecord = (name: string) => ({
    name,
    isDefault: name === defaultPrinterName,
    attributes: ['RAW-ONLY'],
    status: [] as string[],
  });

  return {
    getPrinters() {
      return [printerRecord(defaultPrinterName)];
    },
    getPrinter(name: string) {
      return printerRecord(name || defaultPrinterName);
    },
    printDirect(opts: {
      data: Buffer | Uint8Array | string;
      printer?: string;
      type?: string;
      success?: (jobId: string) => void;
      error?: (err: Error) => void;
    }) {
      const target =
        !opts.printer || opts.printer === 'auto' ? defaultPrinterName : opts.printer;
      const buf = Buffer.isBuffer(opts.data)
        ? opts.data
        : Buffer.from(opts.data as string | Uint8Array);
      void printRawToWindowsPrinter(target, buf)
        .then(() => opts.success?.('1'))
        .catch((err: unknown) => {
          const error = err instanceof Error ? err : new Error(String(err));
          console.warn('[print] printDirect error:', error.message);
          opts.error?.(error);
        });
    },
  };
}
