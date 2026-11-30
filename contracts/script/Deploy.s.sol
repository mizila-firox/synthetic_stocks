// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "../src/core/StockRegistry.sol";
import "../src/core/SyntheticToken.sol";
import "../src/core/CollateralVault.sol";
import "../src/core/LiquidationEngine.sol";
import "../src/oracles/OracleRouter.sol";
import "../src/oracles/KeeperOracle.sol";
import "../src/markets/Markets.sol";

/**
 * @title DeploySynthetics
 * @notice Main deployment script for the synthetic stocks protocol
 */
contract DeploySynthetics is Script {
    // Deployed contract addresses
    address public stockRegistry;
    address public oracleRouter;
    address public keeperOracle;
    address public syntheticTokenFactory;
    address public collateralVault;
    address public liquidationEngine;
    address public usMarket;
    address public brazilMarket;

    // Configuration
    address public admin;
    address public pythOracle;

    function run() external {
        // Load configuration
        admin = vm.envOr("ADMIN_ADDRESS", msg.sender);
        pythOracle = vm.envOr("PYTH_ORACLE", address(0));

        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        vm.startBroadcast(deployerPrivateKey);

        // 1. Deploy StockRegistry
        console.log("Deploying StockRegistry...");
        stockRegistry = address(new StockRegistry(admin));
        console.log("StockRegistry deployed at:", stockRegistry);

        // 2. Deploy KeeperOracle
        console.log("Deploying KeeperOracle...");
        keeperOracle = address(new KeeperOracle(admin));
        console.log("KeeperOracle deployed at:", keeperOracle);

        // 3. Deploy OracleRouter
        console.log("Deploying OracleRouter...");
        oracleRouter = address(
            new OracleRouter(stockRegistry, pythOracle, admin)
        );
        console.log("OracleRouter deployed at:", oracleRouter);

        // 4. Configure OracleRouter with KeeperOracle
        OracleRouter(oracleRouter).setKeeperOracle(keeperOracle);

        // 5. Deploy CollateralVault
        console.log("Deploying CollateralVault...");
        collateralVault = address(
            new CollateralVault(stockRegistry, oracleRouter, admin)
        );
        console.log("CollateralVault deployed at:", collateralVault);

        // 6. Deploy SyntheticTokenFactory
        console.log("Deploying SyntheticTokenFactory...");
        syntheticTokenFactory = address(
            new SyntheticTokenFactory(stockRegistry, admin)
        );
        console.log(
            "SyntheticTokenFactory deployed at:",
            syntheticTokenFactory
        );

        // 7. Deploy LiquidationEngine
        console.log("Deploying LiquidationEngine...");
        liquidationEngine = address(
            new LiquidationEngine(
                collateralVault,
                stockRegistry,
                oracleRouter,
                admin
            )
        );
        console.log("LiquidationEngine deployed at:", liquidationEngine);

        // 8. Configure CollateralVault
        CollateralVault(payable(collateralVault)).setLiquidationEngine(
            liquidationEngine
        );

        // 9. Deploy Market Controllers
        console.log("Deploying USMarket...");
        usMarket = address(
            new USMarket(stockRegistry, collateralVault, oracleRouter, admin)
        );
        console.log("USMarket deployed at:", usMarket);

        console.log("Deploying BrazilMarket...");
        brazilMarket = address(
            new BrazilMarket(
                stockRegistry,
                collateralVault,
                oracleRouter,
                admin
            )
        );
        console.log("BrazilMarket deployed at:", brazilMarket);

        // 10. Configure StockRegistry with OracleRouter
        StockRegistry(stockRegistry).setOracleRouter(oracleRouter);

        vm.stopBroadcast();

        // Log summary
        console.log("\n========== DEPLOYMENT SUMMARY ==========");
        console.log("StockRegistry:          ", stockRegistry);
        console.log("OracleRouter:           ", oracleRouter);
        console.log("KeeperOracle:           ", keeperOracle);
        console.log("SyntheticTokenFactory:  ", syntheticTokenFactory);
        console.log("CollateralVault:        ", collateralVault);
        console.log("LiquidationEngine:      ", liquidationEngine);
        console.log("USMarket:               ", usMarket);
        console.log("BrazilMarket:           ", brazilMarket);
        console.log("==========================================\n");
    }
}

/**
 * @title RegisterStocks
 * @notice Script to register stocks in the registry
 */
contract RegisterStocks is Script {
    function run() external {
        address stockRegistryAddr = vm.envAddress("STOCK_REGISTRY");
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        StockRegistry registry = StockRegistry(stockRegistryAddr);

        vm.startBroadcast(deployerPrivateKey);

        // Register US stocks
        _registerUSStocks(registry);

        // Register Brazilian stocks
        _registerBrazilianStocks(registry);

        vm.stopBroadcast();
    }

    function _registerUSStocks(StockRegistry registry) internal {
        // Top US stocks
        bytes32[] memory symbols = new bytes32[](10);
        bytes32[] memory names = new bytes32[](10);
        uint8[] memory exchanges = new uint8[](10);
        address[] memory chainlinkFeeds = new address[](10);
        bytes32[] memory pythPriceIds = new bytes32[](10);
        uint8[] memory decimalsArr = new uint8[](10);

        // AAPL
        symbols[0] = bytes32("AAPL");
        names[0] = bytes32("Apple Inc.");
        exchanges[0] = 1; // NASDAQ
        chainlinkFeeds[0] = address(0);
        pythPriceIds[
            0
        ] = 0x49f6b65cb1de6b10eaf75e7c03ca029c306d0357e91b5311b175084a5ad55688;
        decimalsArr[0] = 8;

        // MSFT
        symbols[1] = bytes32("MSFT");
        names[1] = bytes32("Microsoft Corporation");
        exchanges[1] = 1;
        chainlinkFeeds[1] = address(0);
        pythPriceIds[
            1
        ] = 0xd0ca23c1cc005e004ccf1db5bf76aeb6a49218f43dac3d4b275e92de12ded4d1;
        decimalsArr[1] = 8;

        // GOOGL
        symbols[2] = bytes32("GOOGL");
        names[2] = bytes32("Alphabet Inc.");
        exchanges[2] = 1;
        chainlinkFeeds[2] = address(0);
        pythPriceIds[
            2
        ] = 0xe65ff435be42630439c96396653a342829e877e2aafaeaf1a10d0ee5fd2cf3f2;
        decimalsArr[2] = 8;

        // AMZN
        symbols[3] = bytes32("AMZN");
        names[3] = bytes32("Amazon.com Inc.");
        exchanges[3] = 1;
        chainlinkFeeds[3] = address(0);
        pythPriceIds[
            3
        ] = 0xb5d0e0fa58a1fbc8c5cdaf71cf36cf8d46070e589e279a0fa7aabe5dff80e7b5;
        decimalsArr[3] = 8;

        // NVDA
        symbols[4] = bytes32("NVDA");
        names[4] = bytes32("NVIDIA Corporation");
        exchanges[4] = 1;
        chainlinkFeeds[4] = address(0);
        pythPriceIds[
            4
        ] = 0x36032e522b810babd8e3148e9f0d588af9e95e93b97ffb58566b837fdbd31f7f;
        decimalsArr[4] = 8;

        // TSLA
        symbols[5] = bytes32("TSLA");
        names[5] = bytes32("Tesla Inc.");
        exchanges[5] = 1;
        chainlinkFeeds[5] = address(0);
        pythPriceIds[
            5
        ] = 0x16dad506d7db8da01c87581c87ca897a012a153557d4d578c3b9c9e1bc0632f1;
        decimalsArr[5] = 8;

        // JPM
        symbols[6] = bytes32("JPM");
        names[6] = bytes32("JPMorgan Chase");
        exchanges[6] = 0; // NYSE
        chainlinkFeeds[6] = address(0);
        pythPriceIds[6] = bytes32(0);
        decimalsArr[6] = 8;

        // V
        symbols[7] = bytes32("V");
        names[7] = bytes32("Visa Inc.");
        exchanges[7] = 0;
        chainlinkFeeds[7] = address(0);
        pythPriceIds[7] = bytes32(0);
        decimalsArr[7] = 8;

        // MA
        symbols[8] = bytes32("MA");
        names[8] = bytes32("Mastercard Inc.");
        exchanges[8] = 0;
        chainlinkFeeds[8] = address(0);
        pythPriceIds[8] = bytes32(0);
        decimalsArr[8] = 8;

        // UNH
        symbols[9] = bytes32("UNH");
        names[9] = bytes32("UnitedHealth Group");
        exchanges[9] = 0;
        chainlinkFeeds[9] = address(0);
        pythPriceIds[9] = bytes32(0);
        decimalsArr[9] = 8;

        registry.registerStockBatch(
            symbols,
            names,
            exchanges,
            chainlinkFeeds,
            pythPriceIds,
            decimalsArr
        );

        console.log("Registered 10 US stocks");
    }

    function _registerBrazilianStocks(StockRegistry registry) internal {
        // Top Brazilian stocks
        bytes32[] memory symbols = new bytes32[](10);
        bytes32[] memory names = new bytes32[](10);
        uint8[] memory exchanges = new uint8[](10);
        address[] memory chainlinkFeeds = new address[](10);
        bytes32[] memory pythPriceIds = new bytes32[](10);
        uint8[] memory decimalsArr = new uint8[](10);

        // PETR4
        symbols[0] = bytes32("PETR4");
        names[0] = bytes32("Petrobras PN");
        exchanges[0] = 2; // B3
        chainlinkFeeds[0] = address(0);
        pythPriceIds[0] = bytes32(0);
        decimalsArr[0] = 8;

        // VALE3
        symbols[1] = bytes32("VALE3");
        names[1] = bytes32("Vale ON");
        exchanges[1] = 2;
        chainlinkFeeds[1] = address(0);
        pythPriceIds[1] = bytes32(0);
        decimalsArr[1] = 8;

        // ITUB4
        symbols[2] = bytes32("ITUB4");
        names[2] = bytes32("Itau Unibanco PN");
        exchanges[2] = 2;
        chainlinkFeeds[2] = address(0);
        pythPriceIds[2] = bytes32(0);
        decimalsArr[2] = 8;

        // BBDC4
        symbols[3] = bytes32("BBDC4");
        names[3] = bytes32("Bradesco PN");
        exchanges[3] = 2;
        chainlinkFeeds[3] = address(0);
        pythPriceIds[3] = bytes32(0);
        decimalsArr[3] = 8;

        // ABEV3
        symbols[4] = bytes32("ABEV3");
        names[4] = bytes32("Ambev ON");
        exchanges[4] = 2;
        chainlinkFeeds[4] = address(0);
        pythPriceIds[4] = bytes32(0);
        decimalsArr[4] = 8;

        // WEGE3
        symbols[5] = bytes32("WEGE3");
        names[5] = bytes32("WEG ON");
        exchanges[5] = 2;
        chainlinkFeeds[5] = address(0);
        pythPriceIds[5] = bytes32(0);
        decimalsArr[5] = 8;

        // B3SA3
        symbols[6] = bytes32("B3SA3");
        names[6] = bytes32("B3 ON");
        exchanges[6] = 2;
        chainlinkFeeds[6] = address(0);
        pythPriceIds[6] = bytes32(0);
        decimalsArr[6] = 8;

        // RENT3
        symbols[7] = bytes32("RENT3");
        names[7] = bytes32("Localiza ON");
        exchanges[7] = 2;
        chainlinkFeeds[7] = address(0);
        pythPriceIds[7] = bytes32(0);
        decimalsArr[7] = 8;

        // SUZB3
        symbols[8] = bytes32("SUZB3");
        names[8] = bytes32("Suzano ON");
        exchanges[8] = 2;
        chainlinkFeeds[8] = address(0);
        pythPriceIds[8] = bytes32(0);
        decimalsArr[8] = 8;

        // EMBR3
        symbols[9] = bytes32("EMBR3");
        names[9] = bytes32("Embraer ON");
        exchanges[9] = 2;
        chainlinkFeeds[9] = address(0);
        pythPriceIds[9] = bytes32(0);
        decimalsArr[9] = 8;

        registry.registerStockBatch(
            symbols,
            names,
            exchanges,
            chainlinkFeeds,
            pythPriceIds,
            decimalsArr
        );

        console.log("Registered 10 Brazilian stocks");
    }
}

/**
 * @title DeploySyntheticTokens
 * @notice Script to deploy synthetic tokens for registered stocks
 */
contract DeploySyntheticTokens is Script {
    function run() external {
        address stockRegistryAddr = vm.envAddress("STOCK_REGISTRY");
        address factoryAddr = vm.envAddress("SYNTHETIC_TOKEN_FACTORY");
        address collateralVaultAddr = vm.envAddress("COLLATERAL_VAULT");
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        StockRegistry registry = StockRegistry(stockRegistryAddr);
        SyntheticTokenFactory factory = SyntheticTokenFactory(factoryAddr);

        vm.startBroadcast(deployerPrivateKey);

        // Get all symbols
        bytes32[] memory symbols = registry.getAllSymbols();

        for (uint256 i = 0; i < symbols.length; i++) {
            IStockRegistry.StockInfo memory stock = registry.getStock(
                symbols[i]
            );

            // Check if token already exists
            if (factory.getSyntheticToken(symbols[i]) != address(0)) {
                continue;
            }

            // Deploy synthetic token
            string memory name = _bytes32ToString(stock.name);
            address token = factory.deploySyntheticToken(
                symbols[i],
                name,
                stock.exchange,
                collateralVaultAddr
            );

            // Register in stock registry
            registry.setSyntheticToken(symbols[i], token);

            // Activate stock
            registry.activateStock(symbols[i]);

            console.log(
                "Deployed sToken for:",
                _bytes32ToString(symbols[i]),
                "at:",
                token
            );
        }

        vm.stopBroadcast();
    }

    function _bytes32ToString(
        bytes32 value
    ) internal pure returns (string memory) {
        bytes memory result = new bytes(32);
        uint256 len = 0;

        for (uint256 i = 0; i < 32; i++) {
            if (value[i] != 0) {
                result[len] = value[i];
                len++;
            }
        }

        bytes memory trimmed = new bytes(len);
        for (uint256 i = 0; i < len; i++) {
            trimmed[i] = result[i];
        }

        return string(trimmed);
    }
}
