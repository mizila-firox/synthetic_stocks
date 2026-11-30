/**
 * EVM Keeper Bot
 *
 * Off-chain keeper that:
 * - Fetches prices from aggregator
 * - Updates KeeperOracle contract with latest prices
 * - Monitors positions for liquidation opportunities
 * - Executes liquidations when profitable
 */

import { ethers, Contract, JsonRpcProvider, Wallet } from "ethers";
import cron from "node-cron";
import { createLogger, format, transports } from "winston";
import { priceAggregator } from "../aggregator";
import { PriceData, ChainConfig, LiquidationOpportunity } from "../types";

const logger = createLogger({
  level: "info",
  format: format.combine(format.timestamp(), format.json()),
  transports: [
    new transports.Console(),
    new transports.File({ filename: "evm-keeper.log" }),
  ],
});

// ABIs (simplified - would import from artifacts in production)
const KEEPER_ORACLE_ABI = [
  "function updatePrice(bytes32 symbol, uint256 price, uint256 timestamp) external",
  "function updatePrices(bytes32[] symbols, uint256[] prices, uint256 timestamp) external",
  "function getPrice(bytes32 symbol) external view returns (uint256 price, uint256 timestamp)",
  "function isStale(bytes32 symbol) external view returns (bool)",
  "function registeredSymbols(uint256) external view returns (bytes32)",
];

const LIQUIDATION_ENGINE_ABI = [
  "function liquidate(uint256 positionId) external returns (uint256)",
  "function isPositionLiquidatable(uint256 positionId) external view returns (bool, uint256)",
  "function calculateLiquidation(uint256 positionId) external view returns (tuple(uint256 positionId, uint256 debtToRepay, uint256 collateralToReceive, uint256 liquidationPenalty))",
];

const COLLATERAL_VAULT_ABI = [
  "function positionIdCounter() external view returns (uint256)",
  "function getPosition(uint256 positionId) external view returns (tuple(address owner, bytes32 stockSymbol, uint256 collateralAmount, uint256 syntheticAmount, uint256 lastUpdateTime, bool isActive))",
  "function getHealthFactor(uint256 positionId) external view returns (uint256)",
];

export class EVMKeeper {
  private provider: JsonRpcProvider;
  private wallet: Wallet;
  private keeperOracle: Contract;
  private liquidationEngine: Contract;
  private collateralVault: Contract;
  private config: ChainConfig;

  // Stock symbols to update
  private symbols: string[] = [];

  // Update settings
  private updateInterval = 60000; // 1 minute
  private maxGasPrice = ethers.parseUnits("50", "gwei");
  private minProfitThreshold = ethers.parseEther("0.01");

  constructor(config: ChainConfig) {
    this.config = config;
    this.provider = new JsonRpcProvider(config.rpcUrl);
    this.wallet = new Wallet(process.env.KEEPER_PRIVATE_KEY!, this.provider);

    this.keeperOracle = new Contract(
      config.contracts.keeperOracle,
      KEEPER_ORACLE_ABI,
      this.wallet
    );

    this.liquidationEngine = new Contract(
      config.contracts.liquidationEngine,
      LIQUIDATION_ENGINE_ABI,
      this.wallet
    );

    this.collateralVault = new Contract(
      config.contracts.collateralVault,
      COLLATERAL_VAULT_ABI,
      this.wallet
    );
  }

  /**
   * Initialize the keeper with stock symbols
   */
  async initialize(symbols: string[]): Promise<void> {
    this.symbols = symbols;
    logger.info(`Initialized EVM Keeper with ${symbols.length} symbols`);
  }

  /**
   * Start the keeper bot
   */
  async start(): Promise<void> {
    logger.info("Starting EVM Keeper Bot...");

    // Schedule price updates every minute
    cron.schedule("* * * * *", async () => {
      try {
        await this.updatePrices();
      } catch (error) {
        logger.error("Price update failed", { error });
      }
    });

    // Check for liquidations every 30 seconds
    cron.schedule("*/30 * * * * *", async () => {
      try {
        await this.checkLiquidations();
      } catch (error) {
        logger.error("Liquidation check failed", { error });
      }
    });

    logger.info("EVM Keeper Bot started");
  }

  /**
   * Update prices for all symbols
   */
  async updatePrices(): Promise<void> {
    logger.info("Updating prices...");

    // Fetch prices from aggregator
    const prices = await priceAggregator.getPrices(this.symbols);

    // Filter stale prices only
    const stalePrices: PriceData[] = [];
    for (const [symbol, priceData] of prices) {
      const isStale = await this.isStale(symbol);
      if (isStale) {
        stalePrices.push(priceData);
      }
    }

    if (stalePrices.length === 0) {
      logger.debug("No stale prices to update");
      return;
    }

    // Check gas price
    const gasPrice = await this.getGasPrice();
    if (gasPrice > this.maxGasPrice) {
      logger.warn("Gas price too high, skipping update", {
        gasPrice: ethers.formatUnits(gasPrice, "gwei"),
        maxGasPrice: ethers.formatUnits(this.maxGasPrice, "gwei"),
      });
      return;
    }

    // Batch update
    await this.batchUpdatePrices(stalePrices);
  }

  /**
   * Check if a symbol's price is stale
   */
  private async isStale(symbol: string): Promise<boolean> {
    try {
      const symbolBytes = ethers.encodeBytes32String(symbol);
      return await this.keeperOracle.isStale(symbolBytes);
    } catch {
      return true; // Assume stale if error
    }
  }

  /**
   * Batch update prices on-chain
   */
  private async batchUpdatePrices(prices: PriceData[]): Promise<void> {
    if (prices.length === 0) return;

    const symbols = prices.map((p) => ethers.encodeBytes32String(p.symbol));
    const priceValues = prices.map((p) =>
      ethers.parseUnits(p.price.toFixed(8), 8)
    );
    const timestamp = Math.floor(Date.now() / 1000);

    try {
      const tx = await this.keeperOracle.updatePrices(
        symbols,
        priceValues,
        timestamp,
        { gasLimit: 500000 }
      );

      logger.info(`Batch price update tx: ${tx.hash}`);
      await tx.wait();
      logger.info(`Updated ${prices.length} prices`);
    } catch (error) {
      logger.error("Batch update failed", { error });
    }
  }

  /**
   * Check for liquidation opportunities
   */
  async checkLiquidations(): Promise<void> {
    logger.debug("Checking for liquidations...");

    const opportunities = await this.findLiquidations();

    for (const opp of opportunities) {
      if (opp.expectedProfit >= this.minProfitThreshold) {
        await this.executeLiquidation(opp);
      }
    }
  }

  /**
   * Find liquidatable positions
   */
  private async findLiquidations(): Promise<LiquidationOpportunity[]> {
    const opportunities: LiquidationOpportunity[] = [];

    try {
      const positionCount = await this.collateralVault.positionIdCounter();

      // Check recent positions (simplified - in production would use indexer)
      const checkCount = Math.min(Number(positionCount), 100);

      for (
        let i = Number(positionCount);
        i > Number(positionCount) - checkCount && i > 0;
        i--
      ) {
        try {
          const [isLiquidatable, healthFactor] =
            await this.liquidationEngine.isPositionLiquidatable(i);

          if (isLiquidatable) {
            const params = await this.liquidationEngine.calculateLiquidation(i);
            const position = await this.collateralVault.getPosition(i);

            const profit =
              BigInt(params.collateralToReceive.toString()) -
              BigInt(params.debtToRepay.toString());

            opportunities.push({
              positionId: i.toString(),
              owner: position.owner,
              debtAmount: params.debtToRepay,
              collateralAmount: params.collateralToReceive,
              expectedProfit: profit,
              healthFactor: Number(healthFactor) / 1e18,
            });
          }
        } catch (error) {
          // Position might not exist or have issues
        }
      }
    } catch (error) {
      logger.error("Error finding liquidations", { error });
    }

    return opportunities;
  }

  /**
   * Execute a liquidation
   */
  private async executeLiquidation(opp: LiquidationOpportunity): Promise<void> {
    logger.info(`Executing liquidation for position ${opp.positionId}`, {
      expectedProfit: ethers.formatEther(opp.expectedProfit),
      healthFactor: opp.healthFactor,
    });

    try {
      const gasPrice = await this.getGasPrice();
      if (gasPrice > this.maxGasPrice) {
        logger.warn("Gas price too high for liquidation");
        return;
      }

      const tx = await this.liquidationEngine.liquidate(opp.positionId, {
        gasLimit: 500000,
      });

      logger.info(`Liquidation tx: ${tx.hash}`);
      const receipt = await tx.wait();

      logger.info(`Liquidation successful`, {
        positionId: opp.positionId,
        gasUsed: receipt.gasUsed.toString(),
      });
    } catch (error) {
      logger.error("Liquidation failed", { positionId: opp.positionId, error });
    }
  }

  /**
   * Get current gas price
   */
  private async getGasPrice(): Promise<bigint> {
    const feeData = await this.provider.getFeeData();
    return feeData.gasPrice || 0n;
  }

  /**
   * Stop the keeper
   */
  async stop(): Promise<void> {
    logger.info("Stopping EVM Keeper Bot...");
    await priceAggregator.close();
  }
}

// Main entry point
async function main() {
  const config: ChainConfig = {
    name: process.env.CHAIN_NAME || "base-sepolia",
    chainId: parseInt(process.env.CHAIN_ID || "84532"),
    rpcUrl: process.env.RPC_URL || "https://sepolia.base.org",
    contracts: {
      stockRegistry: process.env.STOCK_REGISTRY || "",
      oracleRouter: process.env.ORACLE_ROUTER || "",
      keeperOracle: process.env.KEEPER_ORACLE || "",
      collateralVault: process.env.COLLATERAL_VAULT || "",
      liquidationEngine: process.env.LIQUIDATION_ENGINE || "",
    },
  };

  // Load symbols from file or config
  const symbols = [
    "AAPL",
    "MSFT",
    "GOOGL",
    "AMZN",
    "NVDA",
    "META",
    "TSLA",
    "JPM",
    "V",
    "MA",
    "UNH",
    "HD",
    "PG",
    "JNJ",
    "PETR4",
    "VALE3",
    "ITUB4",
    "BBDC4",
    "ABEV3",
    "WEGE3",
  ];

  const keeper = new EVMKeeper(config);
  await keeper.initialize(symbols);
  await keeper.start();

  // Handle shutdown
  process.on("SIGINT", async () => {
    await keeper.stop();
    process.exit(0);
  });
}

main().catch(console.error);
