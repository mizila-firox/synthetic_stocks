/**
 * Data Indexer Service
 *
 * Indexes on-chain events from EVM and Solana for:
 * - Position tracking
 * - Liquidation history
 * - Price feed updates
 * - Analytics and reporting
 */

import { ethers, Contract, JsonRpcProvider } from "ethers";
import { Connection, PublicKey } from "@solana/web3.js";
import Redis from "ioredis";
import cron from "node-cron";
import { createLogger, format, transports } from "winston";
import { ChainConfig, SolanaConfig, PositionData } from "../types";

const logger = createLogger({
  level: "info",
  format: format.combine(format.timestamp(), format.json()),
  transports: [
    new transports.Console(),
    new transports.File({ filename: "indexer.log" }),
  ],
});

// Minimal ABIs for event indexing
const COLLATERAL_VAULT_ABI = [
  "event PositionCreated(uint256 indexed positionId, address indexed owner, bytes32 stockSymbol, address collateralToken, uint256 collateralAmount)",
  "event CollateralDeposited(uint256 indexed positionId, uint256 amount, uint256 newTotal)",
  "event CollateralWithdrawn(uint256 indexed positionId, uint256 amount, uint256 newTotal)",
  "event SyntheticMinted(uint256 indexed positionId, uint256 amount, uint256 newDebt)",
  "event SyntheticBurned(uint256 indexed positionId, uint256 amount, uint256 newDebt)",
  "event PositionClosed(uint256 indexed positionId)",
];

const LIQUIDATION_ENGINE_ABI = [
  "event PositionLiquidated(uint256 indexed positionId, address indexed liquidator, uint256 debtRepaid, uint256 collateralReceived, uint256 bonus)",
  "event PartialLiquidation(uint256 indexed positionId, address indexed liquidator, uint256 debtRepaid, uint256 remainingDebt)",
];

const KEEPER_ORACLE_ABI = [
  "event PriceUpdated(bytes32 indexed symbol, uint256 price, uint256 timestamp, address indexed keeper)",
  "event BatchPriceUpdated(uint256 symbolCount, uint256 timestamp, address indexed keeper)",
];

interface IndexedEvent {
  blockNumber: number;
  transactionHash: string;
  eventName: string;
  args: Record<string, any>;
  timestamp: number;
}

interface PositionStats {
  totalPositions: number;
  activePositions: number;
  totalCollateralUsd: number;
  totalDebtUsd: number;
  averageHealthFactor: number;
}

interface LiquidationStats {
  totalLiquidations: number;
  totalValueLiquidated: number;
  averageLiquidationBonus: number;
  topLiquidators: Array<{ address: string; count: number; value: number }>;
}

export class DataIndexer {
  private redis: Redis;
  private evmProvider: JsonRpcProvider;
  private solanaConnection: Connection;
  private evmConfig: ChainConfig;
  private solanaConfig: SolanaConfig;

  // Contract instances
  private collateralVault?: Contract;
  private liquidationEngine?: Contract;
  private keeperOracle?: Contract;

  // State
  private lastEvmBlock = 0;
  private lastSolanaSlot = 0;
  private isRunning = false;

  constructor(evmConfig: ChainConfig, solanaConfig: SolanaConfig) {
    this.evmConfig = evmConfig;
    this.solanaConfig = solanaConfig;

    this.redis = new Redis(process.env.REDIS_URL || "redis://localhost:6379");
    this.evmProvider = new JsonRpcProvider(evmConfig.rpcUrl);
    this.solanaConnection = new Connection(solanaConfig.rpcUrl, "confirmed");
  }

  /**
   * Initialize the indexer
   */
  async initialize(): Promise<void> {
    logger.info("Initializing Data Indexer...");

    // Initialize EVM contracts
    if (this.evmConfig.contracts.collateralVault) {
      this.collateralVault = new Contract(
        this.evmConfig.contracts.collateralVault,
        COLLATERAL_VAULT_ABI,
        this.evmProvider
      );
    }

    if (this.evmConfig.contracts.liquidationEngine) {
      this.liquidationEngine = new Contract(
        this.evmConfig.contracts.liquidationEngine,
        LIQUIDATION_ENGINE_ABI,
        this.evmProvider
      );
    }

    if (this.evmConfig.contracts.keeperOracle) {
      this.keeperOracle = new Contract(
        this.evmConfig.contracts.keeperOracle,
        KEEPER_ORACLE_ABI,
        this.evmProvider
      );
    }

    // Load last indexed blocks from Redis
    const lastEvmBlockStr = await this.redis.get("indexer:lastEvmBlock");
    this.lastEvmBlock = lastEvmBlockStr ? parseInt(lastEvmBlockStr) : 0;

    const lastSolanaSlotStr = await this.redis.get("indexer:lastSolanaSlot");
    this.lastSolanaSlot = lastSolanaSlotStr ? parseInt(lastSolanaSlotStr) : 0;

    logger.info(
      `Starting from EVM block ${this.lastEvmBlock}, Solana slot ${this.lastSolanaSlot}`
    );
  }

  /**
   * Start the indexer
   */
  async start(): Promise<void> {
    this.isRunning = true;
    logger.info("Starting Data Indexer...");

    // Index every 10 seconds
    cron.schedule("*/10 * * * * *", async () => {
      if (!this.isRunning) return;

      try {
        await this.indexEvmEvents();
      } catch (error) {
        logger.error("EVM indexing failed", { error });
      }
    });

    // Calculate stats every minute
    cron.schedule("* * * * *", async () => {
      if (!this.isRunning) return;

      try {
        await this.calculateStats();
      } catch (error) {
        logger.error("Stats calculation failed", { error });
      }
    });

    // Subscribe to real-time EVM events
    await this.subscribeToEvmEvents();

    logger.info("Data Indexer started");
  }

  /**
   * Subscribe to real-time EVM events
   */
  private async subscribeToEvmEvents(): Promise<void> {
    if (this.collateralVault) {
      this.collateralVault.on("PositionCreated", async (...args) => {
        const event = args[args.length - 1];
        await this.handlePositionCreated(event);
      });

      this.collateralVault.on("PositionClosed", async (...args) => {
        const event = args[args.length - 1];
        await this.handlePositionClosed(event);
      });
    }

    if (this.liquidationEngine) {
      this.liquidationEngine.on("PositionLiquidated", async (...args) => {
        const event = args[args.length - 1];
        await this.handleLiquidation(event);
      });
    }

    logger.info("Subscribed to EVM events");
  }

  /**
   * Index historical EVM events
   */
  private async indexEvmEvents(): Promise<void> {
    const currentBlock = await this.evmProvider.getBlockNumber();

    if (currentBlock <= this.lastEvmBlock) {
      return;
    }

    // Index in chunks of 1000 blocks
    const fromBlock = this.lastEvmBlock + 1;
    const toBlock = Math.min(fromBlock + 1000, currentBlock);

    logger.debug(`Indexing EVM blocks ${fromBlock} to ${toBlock}`);

    if (this.collateralVault) {
      const events = await this.collateralVault.queryFilter(
        "*",
        fromBlock,
        toBlock
      );
      for (const event of events) {
        await this.processEvmEvent(event);
      }
    }

    if (this.liquidationEngine) {
      const events = await this.liquidationEngine.queryFilter(
        "*",
        fromBlock,
        toBlock
      );
      for (const event of events) {
        await this.processEvmEvent(event);
      }
    }

    this.lastEvmBlock = toBlock;
    await this.redis.set("indexer:lastEvmBlock", toBlock.toString());
  }

  /**
   * Process an EVM event
   */
  private async processEvmEvent(event: any): Promise<void> {
    const indexed: IndexedEvent = {
      blockNumber: event.blockNumber,
      transactionHash: event.transactionHash,
      eventName: event.fragment.name,
      args: {},
      timestamp: Date.now(),
    };

    // Extract args
    event.fragment.inputs.forEach((input: any, index: number) => {
      indexed.args[input.name] = event.args[index].toString();
    });

    // Store event
    const key = `event:${this.evmConfig.chainId}:${event.transactionHash}:${event.index}`;
    await this.redis.set(key, JSON.stringify(indexed));

    // Add to event list
    await this.redis.lpush(`events:${indexed.eventName}`, key);
    await this.redis.ltrim(`events:${indexed.eventName}`, 0, 999); // Keep last 1000

    logger.debug(`Indexed ${indexed.eventName}`, { tx: event.transactionHash });
  }

  /**
   * Handle position created event
   */
  private async handlePositionCreated(event: any): Promise<void> {
    const positionId = event.args.positionId.toString();
    const owner = event.args.owner;
    const stockSymbol = ethers.decodeBytes32String(event.args.stockSymbol);

    // Store position
    const position: PositionData = {
      id: positionId,
      owner,
      stockSymbol,
      collateralAmount: event.args.collateralAmount,
      syntheticAmount: 0n,
      healthFactor: Infinity,
      isLiquidatable: false,
    };

    await this.redis.hset("positions", positionId, JSON.stringify(position));
    await this.redis.sadd(`positions:owner:${owner}`, positionId);
    await this.redis.sadd(`positions:stock:${stockSymbol}`, positionId);

    // Increment counter
    await this.redis.incr("stats:totalPositions");
    await this.redis.incr("stats:activePositions");

    logger.info(`Position created: ${positionId} for ${stockSymbol}`);
  }

  /**
   * Handle position closed event
   */
  private async handlePositionClosed(event: any): Promise<void> {
    const positionId = event.args.positionId.toString();

    // Update position
    const positionStr = await this.redis.hget("positions", positionId);
    if (positionStr) {
      const position: PositionData = JSON.parse(positionStr);
      position.isLiquidatable = false;
      position.collateralAmount = 0n;
      position.syntheticAmount = 0n;

      await this.redis.hset("positions", positionId, JSON.stringify(position));
    }

    await this.redis.decr("stats:activePositions");

    logger.info(`Position closed: ${positionId}`);
  }

  /**
   * Handle liquidation event
   */
  private async handleLiquidation(event: any): Promise<void> {
    const positionId = event.args.positionId.toString();
    const liquidator = event.args.liquidator;
    const debtRepaid = event.args.debtRepaid;
    const collateralReceived = event.args.collateralReceived;

    // Record liquidation
    const liquidation = {
      positionId,
      liquidator,
      debtRepaid: debtRepaid.toString(),
      collateralReceived: collateralReceived.toString(),
      bonus: event.args.bonus.toString(),
      timestamp: Date.now(),
    };

    await this.redis.lpush("liquidations", JSON.stringify(liquidation));
    await this.redis.ltrim("liquidations", 0, 999);

    // Update liquidator stats
    await this.redis.hincrby(`liquidator:${liquidator}`, "count", 1);
    await this.redis.hincrby(
      `liquidator:${liquidator}`,
      "value",
      Number(collateralReceived)
    );

    // Update global stats
    await this.redis.incr("stats:totalLiquidations");
    await this.redis.incrbyfloat(
      "stats:totalLiquidatedValue",
      Number(collateralReceived)
    );

    logger.info(`Liquidation: ${positionId} by ${liquidator}`);
  }

  /**
   * Calculate aggregate stats
   */
  private async calculateStats(): Promise<void> {
    // Position stats
    const positionStats: PositionStats = {
      totalPositions: parseInt(
        (await this.redis.get("stats:totalPositions")) || "0"
      ),
      activePositions: parseInt(
        (await this.redis.get("stats:activePositions")) || "0"
      ),
      totalCollateralUsd: 0,
      totalDebtUsd: 0,
      averageHealthFactor: 0,
    };

    // Liquidation stats
    const liquidationStats: LiquidationStats = {
      totalLiquidations: parseInt(
        (await this.redis.get("stats:totalLiquidations")) || "0"
      ),
      totalValueLiquidated: parseFloat(
        (await this.redis.get("stats:totalLiquidatedValue")) || "0"
      ),
      averageLiquidationBonus: 0.05,
      topLiquidators: [],
    };

    // Store stats
    await this.redis.set("stats:positions", JSON.stringify(positionStats));
    await this.redis.set(
      "stats:liquidations",
      JSON.stringify(liquidationStats)
    );

    logger.debug("Updated stats", { positions: positionStats.activePositions });
  }

  /**
   * Get position stats
   */
  async getPositionStats(): Promise<PositionStats | null> {
    const statsStr = await this.redis.get("stats:positions");
    return statsStr ? JSON.parse(statsStr) : null;
  }

  /**
   * Get liquidation stats
   */
  async getLiquidationStats(): Promise<LiquidationStats | null> {
    const statsStr = await this.redis.get("stats:liquidations");
    return statsStr ? JSON.parse(statsStr) : null;
  }

  /**
   * Get positions by owner
   */
  async getPositionsByOwner(owner: string): Promise<PositionData[]> {
    const positionIds = await this.redis.smembers(`positions:owner:${owner}`);
    const positions: PositionData[] = [];

    for (const id of positionIds) {
      const posStr = await this.redis.hget("positions", id);
      if (posStr) {
        positions.push(JSON.parse(posStr));
      }
    }

    return positions;
  }

  /**
   * Get recent liquidations
   */
  async getRecentLiquidations(count = 10): Promise<any[]> {
    const liquidations = await this.redis.lrange("liquidations", 0, count - 1);
    return liquidations.map((l) => JSON.parse(l));
  }

  /**
   * Stop the indexer
   */
  async stop(): Promise<void> {
    logger.info("Stopping Data Indexer...");
    this.isRunning = false;

    // Remove event listeners
    if (this.collateralVault) {
      this.collateralVault.removeAllListeners();
    }
    if (this.liquidationEngine) {
      this.liquidationEngine.removeAllListeners();
    }

    await this.redis.quit();
    logger.info("Data Indexer stopped");
  }
}

// Main entry point
async function main() {
  const evmConfig: ChainConfig = {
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

  const solanaConfig: SolanaConfig = {
    cluster: (process.env.SOLANA_CLUSTER as any) || "devnet",
    rpcUrl: process.env.SOLANA_RPC_URL || "https://api.devnet.solana.com",
    programs: {
      stockRegistry: process.env.SOLANA_STOCK_REGISTRY || "",
      synthFactory: process.env.SOLANA_SYNTH_FACTORY || "",
      collateralVault: process.env.SOLANA_COLLATERAL_VAULT || "",
      priceOracle: process.env.SOLANA_PRICE_ORACLE || "",
      liquidationEngine: process.env.SOLANA_LIQUIDATION_ENGINE || "",
    },
  };

  const indexer = new DataIndexer(evmConfig, solanaConfig);
  await indexer.initialize();
  await indexer.start();

  // Handle shutdown
  process.on("SIGINT", async () => {
    await indexer.stop();
    process.exit(0);
  });
}

main().catch(console.error);
