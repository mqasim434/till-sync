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
    characterSet?: CharacterSet;
    removeSpecialCharacters?: boolean;
    lineCharacter?: string;
    options?: { timeout?: number };
  }

  export class ThermalPrinter {
    constructor(options: ThermalPrinterOptions);
    isPrinterConnected(): Promise<boolean>;
    alignCenter(): void;
    alignLeft(): void;
    bold(enabled: boolean): void;
    println(text: string): void;
    drawLine(): void;
    leftRight(left: string, right: string): void;
    newLine(): void;
    cut(): void;
    execute(): Promise<void>;
  }
}
