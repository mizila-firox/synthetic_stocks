/**
 * Solana Keeper Bot
 *
 * Off-chain keeper for Solana programs:
 * - Fetches prices from aggregator
 * - Updates price_oracle program via Pyth or keeper transactions
 * - Monitors positions for liquidation opportunities
 * - Executes liquidations when profitable
 */

import {
  Connection,
  Keypair,
  PublicKey,
  Transaction,
  sendAndConfirmTransaction,
  SystemProgram,
  LAMPORTS_PER_SOL,
} from "@solana/web3.js";
import { AnchorProvider, Program, Wallet, BN } from "@coral-xyz/anchor";
import { PriceServiceConnection } from "@pythnetwork/price-service-client";
import cron from "node-cron";
import { createLogger, format, transports } from "winston";
import { priceAggregator } from "../aggregator";
import { PriceData, SolanaConfig } from "../types";
import * as fs from "fs";

const logger = createLogger({
  level: "info",
  format: format.combine(format.timestamp(), format.json()),
  transports: [
    new transports.Console(),
    new transports.File({ filename: "solana-keeper.log" }),
  ],
});

// IDL types (simplified - would import from generated IDL in production)
interface PriceOracleProgram {
  methods: {
    updatePriceFromKeeper: (price: BN, confidence: BN) => any;
  };
  account: {
    priceFeed: {
      fetch: (address: PublicKey) => Promise<any>;
    };
  };
}

interface LiquidationEngineProgram {
  methods: {
    liquidate: (debtToRepay: BN) => any;
  };
  account: {
    engine: {
      fetch: (address: PublicKey) => Promise<any>;
    };
  };
}

export class SolanaKeeper {
  private connection: Connection;
  private wallet: Keypair;
  private provider: AnchorProvider;
  private pythConnection: PriceServiceConnection;
  private config: SolanaConfig;

  private symbols: string[] = [];
  // Programs - would be initialized with actual IDL in production
  private priceOracleProgram: any;
  private liquidationEngineProgram: any;

  // Pyth price IDs for stocks
  private pythPriceIds: Map<string, string> = new Map([
    [
      "AAPL",
      "0x49f6b65cb1de6b10eaf75e7c03ca029c306d0357e91b5311b175084a5ad55688",
    ],
    [
      "MSFT",
      "0xd0ca23c1cc005e004ccf1db5bf76aeb6a49218f43dac3d4b275e92de12ded4d1",
    ],
    [
      "GOOGL",
      "0xe65ff435be42630439c96396653a342829e877e2aafaeaf1a10d0ee5fd2cf3f2",
    ],
    [
      "AMZN",
      "0xb5d0e0fa58a1fbc8c5cdaf71cf36cf8d46070e589e279a0fa7aabe5dff80e7b5",
    ],
    [
      "NVDA",
      "0x36032e522b810babd8e3148e9f0d588af9e95e93b97ffb58566b837fdbd31f7f",
    ],
    [
      "TSLA",
      "0x16dad506d7db8da01c87581c87ca897a012a153557d4d578c3b9c9e1bc0632f1",
    ],
  ]);

  constructor(config: SolanaConfig) {
    this.config = config;
    this.connection = new Connection(config.rpcUrl, "confirmed");

    // Load wallet from keypair file
    const walletPath =
      process.env.SOLANA_WALLET_PATH || "~/.config/solana/id.json";
    const expandedPath = walletPath.replace("~", process.env.HOME || "");
    const keypairData = JSON.parse(fs.readFileSync(expandedPath, "utf-8"));
    this.wallet = Keypair.fromSecretKey(Uint8Array.from(keypairData));

    // Create provider
    const wallet = new Wallet(this.wallet);
    this.provider = new AnchorProvider(this.connection, wallet, {
      commitment: "confirmed",
    });

    // Connect to Pyth price service
    this.pythConnection = new PriceServiceConnection(
      process.env.PYTH_PRICE_SERVICE_URL || "https://hermes.pyth.network",
      { priceFeedRequestConfig: { binary: true } }
    );
  }

  /**
   * Initialize with stock symbols
   */
  async initialize(symbols: string[]): Promise<void> {
    this.symbols = symbols;

    // Load programs (would use actual IDL in production)
    // this.priceOracleProgram = new Program(...);
    // this.liquidationEngineProgram = new Program(...);

    logger.info(
      `Initialized Solana Keeper with ${symbols.length} symbols on ${this.config.cluster}`
    );
    logger.info(`Wallet: ${this.wallet.publicKey.toBase58()}`);

    // Check wallet balance
    const balance = await this.connection.getBalance(this.wallet.publicKey);
    logger.info(`Wallet balance: ${balance / LAMPORTS_PER_SOL} SOL`);
  }

  /**
   * Start the keeper bot
   */
  async start(): Promise<void> {
    logger.info("Starting Solana Keeper Bot...");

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

    // Subscribe to Pyth prices for real-time updates
    await this.subscribeToPythPrices();

    logger.info("Solana Keeper Bot started");
  }

  /**
   * Subscribe to Pyth real-time price updates
   */
  private async subscribeToPythPrices(): Promise<void> {
    const priceIds = Array.from(this.pythPriceIds.values());

    this.pythConnection.subscribePriceFeedUpdates(priceIds, (priceFeed) => {
      const symbol = this.getSymbolFromPriceId(priceFeed.id);
      if (symbol) {
        const price = priceFeed.getPriceNoOlderThan(60);
        if (price) {
          logger.debug(`Pyth price update: ${symbol} = $${price.price}`);
          // Could trigger immediate update for significant price changes
        }
      }
    });

    logger.info(`Subscribed to ${priceIds.length} Pyth price feeds`);
  }

  /**
   * Get symbol from Pyth price ID
   */
  private getSymbolFromPriceId(priceId: string): string | undefined {
    for (const [symbol, id] of this.pythPriceIds) {
      if (id.toLowerCase() === priceId.toLowerCase()) {
        return symbol;
      }
    }
    return undefined;
  }

  /**
   * Update prices for all symbols
   */
  async updatePrices(): Promise<void> {
    logger.info("Updating prices on Solana...");

    // Get prices from aggregator for non-Pyth stocks
    const nonPythSymbols = this.symbols.filter(
      (s) => !this.pythPriceIds.has(s)
    );
    const prices = await priceAggregator.getPrices(nonPythSymbols);

    // Update each price on-chain
    for (const [symbol, priceData] of prices) {
      try {
        await this.updatePriceOnChain(symbol, priceData);
      } catch (error) {
        logger.error(`Failed to update ${symbol}`, { error });
      }
    }

    logger.info(`Updated ${prices.size} prices`);
  }

  /**
   * Update a single price on-chain
   */
  private async updatePriceOnChain(
    symbol: string,
    priceData: PriceData
  ): Promise<void> {
    // Convert symbol to bytes
    const symbolBytes = Buffer.alloc(8);
    symbolBytes.write(symbol);

    // Find PDA for price feed
    const [priceFeedPda] = PublicKey.findProgramAddressSync(
      [Buffer.from("price_feed"), symbolBytes],
      new PublicKey(this.config.programs.priceOracle)
    );

    const [oraclePda] = PublicKey.findProgramAddressSync(
      [Buffer.from("oracle")],
      new PublicKey(this.config.programs.priceOracle)
    );

    // Create instruction
    // In production, would use the actual program instruction
    const price = new BN(Math.floor(priceData.price * 1e8));
    const confidence = new BN(priceData.confidence || 10000);

    logger.debug(`Updating ${symbol}: $${priceData.price}`);

    // Mock transaction for now
    // const tx = await this.priceOracleProgram.methods
    //   .updatePriceFromKeeper(price, confidence)
    //   .accounts({
    //     oracle: oraclePda,
    //     priceFeed: priceFeedPda,
    //     keeper: this.wallet.publicKey,
    //   })
    //   .rpc();

    // logger.info(`Updated ${symbol}, tx: ${tx}`);
  }

  /**
   * Check for liquidation opportunities
   */
  async checkLiquidations(): Promise<void> {
    logger.debug("Checking for liquidations on Solana...");

    // In production, would query positions from collateral_vault program
    // and check health factors

    // const positions = await this.getAtRiskPositions();
    // for (const position of positions) {
    //   if (await this.isLiquidationProfitable(position)) {
    //     await this.executeLiquidation(position);
    //   }
    // }
  }

  /**
   * Get SOL price from Pyth
   */
  async getSolPrice(): Promise<number> {
    const solPriceId =
      "0xef0d8b6fda2ceba41da15d4095d1da392a0d2f8ed0c6c7bc0f4cfac8c280b56d";

    try {
      const priceFeeds = await this.pythConnection.getLatestPriceFeeds([
        solPriceId,
      ]);
      if (priceFeeds && priceFeeds.length > 0) {
        const price = priceFeeds[0].getPriceNoOlderThan(60);
        if (price) {
          return parseFloat(price.price) * Math.pow(10, price.expo);
        }
      }
    } catch (error) {
      logger.error("Failed to get SOL price", { error });
    }

    return 0;
  }

  /**
   * Stop the keeper
   */
  async stop(): Promise<void> {
    logger.info("Stopping Solana Keeper Bot...");
    this.pythConnection.closeWebSocket();
    await priceAggregator.close();
  }
}

// Main entry point
async function main() {
  const config: SolanaConfig = {
    cluster: (process.env.SOLANA_CLUSTER as any) || "devnet",
    rpcUrl: process.env.SOLANA_RPC_URL || "https://api.devnet.solana.com",
    programs: {
      stockRegistry:
        process.env.SOLANA_STOCK_REGISTRY ||
        "StkReg1111111111111111111111111111111111111",
      synthFactory:
        process.env.SOLANA_SYNTH_FACTORY ||
        "SynFac1111111111111111111111111111111111111",
      collateralVault:
        process.env.SOLANA_COLLATERAL_VAULT ||
        "ColVlt1111111111111111111111111111111111111",
      priceOracle:
        process.env.SOLANA_PRICE_ORACLE ||
        "PrcOrc1111111111111111111111111111111111111",
      liquidationEngine:
        process.env.SOLANA_LIQUIDATION_ENGINE ||
        "LiqEng1111111111111111111111111111111111111",
    },
  };

  const symbols = [
    // US Stocks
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
    // Brazilian Stocks
    "PETR4",
    "VALE3",
    "ITUB4",
    "BBDC4",
    "ABEV3",
    "WEGE3",
    "B3SA3",
    "RENT3",
    "SUZB3",
    "EMBR3",
  ];

  const keeper = new SolanaKeeper(config);
  await keeper.initialize(symbols);
  await keeper.start();

  // Handle shutdown
  process.on("SIGINT", async () => {
    await keeper.stop();
    process.exit(0);
  });
}

main().catch(console.error);
