/**
 * Price Aggregator Service
 *
 * Fetches stock prices from multiple sources:
 * - Alpha Vantage (primary for US stocks)
 * - Yahoo Finance (backup via yfinance scraping)
 * - Polygon.io (for real-time if available)
 *
 * Provides:
 * - Multi-source aggregation
 * - Caching with Redis
 * - Rate limiting
 * - Price validation
 */

import axios from "axios";
import Redis from "ioredis";
import { createLogger, format, transports } from "winston";
import { PriceData, PriceSource, AlphaVantageQuote } from "../types";

const logger = createLogger({
  level: "info",
  format: format.combine(format.timestamp(), format.json()),
  transports: [
    new transports.Console(),
    new transports.File({ filename: "aggregator.log" }),
  ],
});

export class PriceAggregator {
  private redis: Redis;
  private alphaVantageKey: string;
  private polygonKey: string;
  private requestCounts: Map<string, number> = new Map();
  private lastRequestTime: Map<string, number> = new Map();

  // Rate limits
  private readonly ALPHA_VANTAGE_RATE_LIMIT = 5; // per minute
  private readonly CACHE_TTL = 60; // seconds

  constructor() {
    this.redis = new Redis(process.env.REDIS_URL || "redis://localhost:6379");
    this.alphaVantageKey = process.env.ALPHA_VANTAGE_API_KEY || "";
    this.polygonKey = process.env.POLYGON_API_KEY || "";
  }

  /**
   * Get price from any available source
   */
  async getPrice(symbol: string): Promise<PriceData | null> {
    // Check cache first
    const cached = await this.getCachedPrice(symbol);
    if (cached) {
      logger.debug(`Cache hit for ${symbol}`);
      return cached;
    }

    // Try sources in order
    const sources = [
      () => this.fetchFromAlphaVantage(symbol),
      () => this.fetchFromYahooFinance(symbol),
    ];

    for (const source of sources) {
      try {
        const price = await source();
        if (price) {
          await this.cachePrice(price);
          return price;
        }
      } catch (error) {
        logger.warn(`Failed to fetch price for ${symbol}`, { error });
      }
    }

    return null;
  }

  /**
   * Batch get prices for multiple symbols
   */
  async getPrices(symbols: string[]): Promise<Map<string, PriceData>> {
    const results = new Map<string, PriceData>();

    // Check cache for all symbols
    const uncached: string[] = [];
    for (const symbol of symbols) {
      const cached = await this.getCachedPrice(symbol);
      if (cached) {
        results.set(symbol, cached);
      } else {
        uncached.push(symbol);
      }
    }

    // Fetch uncached symbols
    for (const symbol of uncached) {
      try {
        const price = await this.getPrice(symbol);
        if (price) {
          results.set(symbol, price);
        }
      } catch (error) {
        logger.error(`Failed to fetch ${symbol}`, { error });
      }

      // Rate limit between requests
      await this.sleep(200);
    }

    return results;
  }

  /**
   * Fetch from Alpha Vantage
   */
  private async fetchFromAlphaVantage(
    symbol: string
  ): Promise<PriceData | null> {
    if (!this.alphaVantageKey) {
      logger.warn("Alpha Vantage API key not configured");
      return null;
    }

    // Rate limiting
    if (!this.checkRateLimit("alpha_vantage", this.ALPHA_VANTAGE_RATE_LIMIT)) {
      logger.warn("Alpha Vantage rate limit exceeded");
      return null;
    }

    try {
      const response = await axios.get(`https://www.alphavantage.co/query`, {
        params: {
          function: "GLOBAL_QUOTE",
          symbol,
          apikey: this.alphaVantageKey,
        },
      });

      const quote: AlphaVantageQuote = response.data["Global Quote"];
      if (!quote || !quote["05. price"]) {
        return null;
      }

      this.incrementRateLimit("alpha_vantage");

      return {
        symbol,
        price: parseFloat(quote["05. price"]),
        timestamp: Date.now(),
        source: PriceSource.ALPHA_VANTAGE,
      };
    } catch (error) {
      logger.error("Alpha Vantage fetch failed", { symbol, error });
      return null;
    }
  }

  /**
   * Fetch from Yahoo Finance (using public endpoint)
   */
  private async fetchFromYahooFinance(
    symbol: string
  ): Promise<PriceData | null> {
    try {
      // Using Yahoo Finance v8 API (public)
      const response = await axios.get(
        `https://query1.finance.yahoo.com/v8/finance/chart/${symbol}`,
        {
          params: {
            interval: "1m",
            range: "1d",
          },
          headers: {
            "User-Agent": "Mozilla/5.0",
          },
        }
      );

      const result = response.data.chart.result?.[0];
      if (!result) {
        return null;
      }

      const price = result.meta.regularMarketPrice;

      return {
        symbol,
        price,
        timestamp: Date.now(),
        source: PriceSource.YAHOO_FINANCE,
      };
    } catch (error) {
      logger.error("Yahoo Finance fetch failed", { symbol, error });
      return null;
    }
  }

  /**
   * Cache a price
   */
  private async cachePrice(price: PriceData): Promise<void> {
    const key = `price:${price.symbol}`;
    await this.redis.setex(key, this.CACHE_TTL, JSON.stringify(price));
  }

  /**
   * Get cached price
   */
  private async getCachedPrice(symbol: string): Promise<PriceData | null> {
    const key = `price:${symbol}`;
    const cached = await this.redis.get(key);
    if (cached) {
      const price = JSON.parse(cached) as PriceData;
      price.source = PriceSource.CACHE;
      return price;
    }
    return null;
  }

  /**
   * Check rate limit
   */
  private checkRateLimit(source: string, limit: number): boolean {
    const now = Date.now();
    const lastTime = this.lastRequestTime.get(source) || 0;

    // Reset counter every minute
    if (now - lastTime > 60000) {
      this.requestCounts.set(source, 0);
      this.lastRequestTime.set(source, now);
    }

    const count = this.requestCounts.get(source) || 0;
    return count < limit;
  }

  /**
   * Increment rate limit counter
   */
  private incrementRateLimit(source: string): void {
    const count = this.requestCounts.get(source) || 0;
    this.requestCounts.set(source, count + 1);

    if (!this.lastRequestTime.has(source)) {
      this.lastRequestTime.set(source, Date.now());
    }
  }

  /**
   * Sleep helper
   */
  private sleep(ms: number): Promise<void> {
    return new Promise((resolve) => setTimeout(resolve, ms));
  }

  /**
   * Get aggregated price from multiple sources
   */
  async getAggregatedPrice(symbol: string): Promise<PriceData | null> {
    const prices: number[] = [];
    const sources: PriceSource[] = [];

    // Fetch from all sources
    const alphaPrice = await this.fetchFromAlphaVantage(symbol);
    if (alphaPrice) {
      prices.push(alphaPrice.price);
      sources.push(PriceSource.ALPHA_VANTAGE);
    }

    const yahooPrice = await this.fetchFromYahooFinance(symbol);
    if (yahooPrice) {
      prices.push(yahooPrice.price);
      sources.push(PriceSource.YAHOO_FINANCE);
    }

    if (prices.length === 0) {
      return null;
    }

    // Calculate median
    prices.sort((a, b) => a - b);
    const median =
      prices.length % 2 === 0
        ? (prices[prices.length / 2 - 1] + prices[prices.length / 2]) / 2
        : prices[Math.floor(prices.length / 2)];

    // Calculate confidence based on deviation
    const maxDeviation = prices.reduce((max, p) => {
      const dev = Math.abs(p - median) / median;
      return Math.max(max, dev);
    }, 0);

    const confidence = Math.max(0, 10000 - Math.floor(maxDeviation * 10000));

    return {
      symbol,
      price: median,
      timestamp: Date.now(),
      confidence,
      source: PriceSource.KEEPER, // Aggregated
    };
  }

  /**
   * Close connections
   */
  async close(): Promise<void> {
    await this.redis.quit();
  }
}

// Export singleton instance
export const priceAggregator = new PriceAggregator();
