declare module 'bonjour-service' {
  interface PublishOptions {
    name: string;
    type: string;
    port: number;
    txt?: Record<string, string>;
  }

  interface PublishedService {
    stop: (cb?: () => void) => void;
  }

  class Bonjour {
    publish(options: PublishOptions): PublishedService;
    destroy(): void;
  }

  export default Bonjour;
}

declare module 'node-thermal-printer' {
  export enum PrinterTypes {
    EPSON = 'epson',
    STAR = 'star',
  }

  export enum CharacterSet {
    PC852_LATIN2 = 'PC852_LATIN2',
    PC437_USA = 'PC437_USA',
  }

  export interface ThermalPrinterOptions {
    type: PrinterTypes;
    interface: string;
    width?: number;
    characterSet?: CharacterSet;
    removeSpecialCharacters?: boolean;
    lineCharacter?: string;
    options?: { timeout?: number };
    driver?: unknown;
  }

  export class ThermalPrinter {
    constructor(options: ThermalPrinterOptions);
    isPrinterConnected(): Promise<boolean>;
    alignCenter(): void;
    alignLeft(): void;
    alignRight(): void;
    bold(enabled: boolean): void;
    println(text: string): void;
    print(text: string): void;
    drawLine(character?: string): void;
    leftRight(left: string, right: string): void;
    newLine(): void;
    cut(): void;
    setTypeFontA(): void;
    setTypeFontB(): void;
    setTextNormal(): void;
    setTextDoubleHeight(): void;
    setTextDoubleWidth(): void;
    setTextQuadArea(): void;
    printImage(image: string): Promise<Buffer>;
    printImageBuffer(buffer: Buffer): Promise<Buffer>;
    printQR(
      str: string,
      settings?: { cellSize?: number; correction?: 'L' | 'M' | 'Q' | 'H'; model?: number },
    ): void;
    execute(): Promise<void>;
  }
}
