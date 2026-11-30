/**
 * Common Utilities for Synthetic Stocks Services
 */

import { createLogger, format, transports, Logger } from "winston";

/**
 * Create a configured logger instance
 */
export function createServiceLogger(serviceName: string): Logger {
  return createLogger({
    level: process.env.LOG_LEVEL || "info",
    format: format.combine(
      format.timestamp(),
      format.label({ label: serviceName }),
      format.printf(({ level, message, label, timestamp, ...meta }) => {
        const metaStr = Object.keys(meta).length ? JSON.stringify(meta) : "";
        return `${timestamp} [${label}] ${level}: ${message} ${metaStr}`;
      })
    ),
    transports: [
      new transports.Console({
        format: format.combine(format.colorize(), format.simple()),
      }),
      new transports.File({
        filename: `logs/${serviceName}.log`,
        maxsize: 10 * 1024 * 1024, // 10MB
        maxFiles: 5,
      }),
    ],
  });
}

/**
 * Sleep utility
 */
export function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

/**
 * Retry with exponential backoff
 */
export async function retry<T>(
  fn: () => Promise<T>,
  options: {
    maxRetries?: number;
    baseDelayMs?: number;
    maxDelayMs?: number;
  } = {}
): Promise<T> {
  const { maxRetries = 3, baseDelayMs = 1000, maxDelayMs = 30000 } = options;

  let lastError: Error | undefined;

  for (let attempt = 0; attempt <= maxRetries; attempt++) {
    try {
      return await fn();
    } catch (error) {
      lastError = error as Error;

      if (attempt < maxRetries) {
        const delay = Math.min(baseDelayMs * Math.pow(2, attempt), maxDelayMs);
        await sleep(delay);
      }
    }
  }

  throw lastError;
}

/**
 * Convert stock symbol to bytes32 format
 */
export function symbolToBytes32(symbol: string): string {
  // Pad symbol to 32 bytes
  const hex = Buffer.from(symbol, "utf8").toString("hex");
  return "0x" + hex.padEnd(64, "0");
}

/**
 * Convert bytes32 to symbol string
 */
export function bytes32ToSymbol(bytes32: string): string {
  // Remove 0x prefix and trailing zeros
  const hex = bytes32.replace("0x", "").replace(/00+$/, "");
  return Buffer.from(hex, "hex").toString("utf8");
}

/**
 * Format price for display
 */
export function formatPrice(price: number | bigint, decimals = 8): string {
  const num = typeof price === "bigint" ? Number(price) : price;
  return (num / Math.pow(10, decimals)).toFixed(2);
}

/**
 * Parse price to scaled integer
 */
export function parsePrice(price: number, decimals = 8): bigint {
  return BigInt(Math.floor(price * Math.pow(10, decimals)));
}

/**
 * Calculate median of an array
 */
export function median(values: number[]): number {
  if (values.length === 0) return 0;

  const sorted = [...values].sort((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);

  if (sorted.length % 2 === 0) {
    return (sorted[mid - 1] + sorted[mid]) / 2;
  }
  return sorted[mid];
}

/**
 * Check if within trading hours (US Eastern)
 */
export function isUSMarketOpen(): boolean {
  const now = new Date();
  const eastern = new Date(
    now.toLocaleString("en-US", { timeZone: "America/New_York" })
  );

  const day = eastern.getDay();
  const hours = eastern.getHours();
  const minutes = eastern.getMinutes();

  // Weekend
  if (day === 0 || day === 6) return false;

  // Regular hours: 9:30 AM - 4:00 PM ET
  const timeInMinutes = hours * 60 + minutes;
  return timeInMinutes >= 9 * 60 + 30 && timeInMinutes < 16 * 60;
}

/**
 * Check if within trading hours (B3 Brasília)
 */
export function isB3MarketOpen(): boolean {
  const now = new Date();
  const brasilia = new Date(
    now.toLocaleString("en-US", { timeZone: "America/Sao_Paulo" })
  );

  const day = brasilia.getDay();
  const hours = brasilia.getHours();

  // Weekend
  if (day === 0 || day === 6) return false;

  // Regular hours: 10:00 AM - 5:00 PM BRT
  return hours >= 10 && hours < 17;
}

/**
 * Rate limiter class
 */
export class RateLimiter {
  private tokens: number;
  private lastRefill: number;
  private readonly maxTokens: number;
  private readonly refillRate: number;

  constructor(requestsPerSecond: number) {
    this.maxTokens = requestsPerSecond;
    this.tokens = requestsPerSecond;
    this.refillRate = requestsPerSecond;
    this.lastRefill = Date.now();
  }

  async acquire(): Promise<void> {
    this.refill();

    while (this.tokens < 1) {
      await sleep(100);
      this.refill();
    }

    this.tokens--;
  }

  private refill(): void {
    const now = Date.now();
    const elapsed = (now - this.lastRefill) / 1000;
    const tokensToAdd = elapsed * this.refillRate;

    this.tokens = Math.min(this.maxTokens, this.tokens + tokensToAdd);
    this.lastRefill = now;
  }
}

/**
 * Environment variable helper
 */
export function requireEnv(name: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Missing required environment variable: ${name}`);
  }
  return value;
}

/**
 * Get optional environment variable with default
 */
export function getEnv(name: string, defaultValue: string): string {
  return process.env[name] || defaultValue;
}

/**
 * Validate Ethereum address
 */
export function isValidAddress(address: string): boolean {
  return /^0x[a-fA-F0-9]{40}$/.test(address);
}

/**
 * Validate Solana address (base58)
 */
export function isValidSolanaAddress(address: string): boolean {
  return /^[1-9A-HJ-NP-Za-km-z]{32,44}$/.test(address);
}

/**
 * Chunk array into smaller arrays
 */
export function chunk<T>(array: T[], size: number): T[][] {
  const chunks: T[][] = [];
  for (let i = 0; i < array.length; i += size) {
    chunks.push(array.slice(i, i + size));
  }
  return chunks;
}

/**
 * Debounce function
 */
export function debounce<T extends (...args: any[]) => any>(
  fn: T,
  delay: number
): (...args: Parameters<T>) => void {
  let timeoutId: NodeJS.Timeout | undefined;

  return (...args: Parameters<T>) => {
    if (timeoutId) clearTimeout(timeoutId);
    timeoutId = setTimeout(() => fn(...args), delay);
  };
}

/**
 * Circuit breaker pattern
 */
export class CircuitBreaker {
  private failures = 0;
  private lastFailure = 0;
  private state: "closed" | "open" | "half-open" = "closed";

  constructor(
    private readonly threshold: number = 5,
    private readonly resetTimeout: number = 60000
  ) {}

  async execute<T>(fn: () => Promise<T>): Promise<T> {
    if (this.state === "open") {
      if (Date.now() - this.lastFailure >= this.resetTimeout) {
        this.state = "half-open";
      } else {
        throw new Error("Circuit breaker is open");
      }
    }

    try {
      const result = await fn();
      this.onSuccess();
      return result;
    } catch (error) {
      this.onFailure();
      throw error;
    }
  }

  private onSuccess(): void {
    this.failures = 0;
    this.state = "closed";
  }

  private onFailure(): void {
    this.failures++;
    this.lastFailure = Date.now();

    if (this.failures >= this.threshold) {
      this.state = "open";
    }
  }

  getState(): string {
    return this.state;
  }
}
