export const startCapture: (width: number, height: number) => boolean;

export const stopCapture: () => void;

export const readFrame: () => ArrayBuffer | null;

export const isRunning: () => boolean;

export const getLastError: () => number;

export const getFrameWidth: () => number;

export const getFrameHeight: () => number;
