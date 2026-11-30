/**
 * Common Types for Synthetic Stocks Services
 */

export interface StockInfo {
  symbol: string;
  name: string;
  exchange: "NYSE" | "NASDAQ" | "B3";
  sector: string;
  marketCapTier: "mega" | "large" | "mid" | "small" | "micro";
  pythPriceId?: string;
  chainlinkFeed?: string;
  decimals: number;
  isActive: boolean;
}

export interface PriceData {
  symbol: string;
  price: number;
  timestamp: number;
  confidence?: number;
  source: PriceSource;
}

export enum PriceSource {
  ALPHA_VANTAGE = "alpha_vantage",
  YAHOO_FINANCE = "yahoo_finance",
  POLYGON = "polygon",
  PYTH = "pyth",
  CHAINLINK = "chainlink",
  KEEPER = "keeper",
  CACHE = "cache",
}

export interface BatchPriceUpdate {
  prices: PriceData[];
  timestamp: number;
  batchId: string;
}

export interface OracleConfig {
  symbol: string;
  primarySource: PriceSource;
  fallbackSources: PriceSource[];
  maxStaleness: number; // seconds
  deviationThreshold: number; // basis points
}

export interface PositionData {
  id: string;
  owner: string;
  stockSymbol: string;
  collateralAmount: bigint;
  syntheticAmount: bigint;
  healthFactor: number;
  isLiquidatable: boolean;
}

export interface LiquidationOpportunity {
  positionId: string;
  owner: string;
  debtAmount: bigint;
  collateralAmount: bigint;
  expectedProfit: bigint;
  healthFactor: number;
}

export interface KeeperConfig {
  updateInterval: number; // ms
  batchSize: number;
  maxGasPrice: bigint;
  minProfitThreshold: bigint;
}

export interface ChainConfig {
  name: string;
  chainId: number;
  rpcUrl: string;
  contracts: {
    stockRegistry: string;
    oracleRouter: string;
    keeperOracle: string;
    collateralVault: string;
    liquidationEngine: string;
  };
}

export interface SolanaConfig {
  cluster: "mainnet-beta" | "devnet" | "localnet";
  rpcUrl: string;
  programs: {
    stockRegistry: string;
    synthFactory: string;
    collateralVault: string;
    priceOracle: string;
    liquidationEngine: string;
  };
}

// API Response types
export interface ApiResponse<T> {
  success: boolean;
  data?: T;
  error?: string;
  timestamp: number;
}

export interface AlphaVantageQuote {
  "01. symbol": string;
  "02. open": string;
  "03. high": string;
  "04. low": string;
  "05. price": string;
  "06. volume": string;
  "07. latest trading day": string;
  "08. previous close": string;
  "09. change": string;
  "10. change percent": string;
}

export interface YahooFinanceQuote {
  symbol: string;
  regularMarketPrice: number;
  regularMarketTime: number;
  regularMarketChange: number;
  regularMarketChangePercent: number;
  regularMarketVolume: number;
}
