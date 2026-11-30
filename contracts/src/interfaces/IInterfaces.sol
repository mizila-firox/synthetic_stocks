// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title ISyntheticToken
 * @notice Interface for synthetic stock tokens
 */
interface ISyntheticToken {
    function mint(address to, uint256 amount) external;
    function burn(address from, uint256 amount) external;
    function symbol() external view returns (string memory);
    function stockSymbol() external view returns (bytes32);
}

/**
 * @title IStockRegistry
 * @notice Interface for the stock registry contract
 */
interface IStockRegistry {
    struct StockInfo {
        bytes32 symbol;           // Stock ticker (e.g., "AAPL")
        bytes32 name;             // Full company name
        uint8 exchange;           // 0=NYSE, 1=NASDAQ, 2=B3
        address chainlinkFeed;    // Chainlink price feed (address(0) if unavailable)
        bytes32 pythPriceId;      // Pyth price ID (bytes32(0) if unavailable)
        address syntheticToken;   // Deployed synthetic token address
        uint8 decimals;           // Price decimals
        bool isActive;            // Whether trading is enabled
        uint256 minCollateralRatio; // Minimum collateral ratio (e.g., 15000 = 150%)
    }

    function getStock(bytes32 symbol) external view returns (StockInfo memory);
    function isStockActive(bytes32 symbol) external view returns (bool);
    function getSyntheticToken(bytes32 symbol) external view returns (address);
    function getStockPrice(bytes32 symbol) external view returns (uint256 price, uint256 timestamp);
}

/**
 * @title IOracleRouter
 * @notice Interface for the oracle router contract
 */
interface IOracleRouter {
    enum OracleSource {
        NONE,
        CHAINLINK,
        PYTH,
        KEEPER
    }

    struct PriceData {
        uint256 price;
        uint256 timestamp;
        uint256 confidence;
        OracleSource source;
    }

    function getPrice(bytes32 symbol) external view returns (PriceData memory);
    function getPriceUnsafe(bytes32 symbol) external view returns (uint256 price);
    function validatePrice(bytes32 symbol, uint256 price) external view returns (bool);
}

/**
 * @title ICollateralVault
 * @notice Interface for the collateral vault contract
 */
interface ICollateralVault {
    struct Position {
        address owner;
        bytes32 stockSymbol;
        uint256 collateralAmount;     // Amount of collateral deposited
        uint256 syntheticAmount;      // Amount of synthetic tokens minted
        uint256 lastUpdateTime;
        bool isActive;
    }

    function deposit(bytes32 stockSymbol) external payable returns (uint256 positionId);
    function depositToken(bytes32 stockSymbol, address token, uint256 amount) external returns (uint256 positionId);
    function withdraw(uint256 positionId, uint256 amount) external;
    function mint(uint256 positionId, uint256 synthAmount) external;
    function burn(uint256 positionId, uint256 synthAmount) external;
    function getPosition(uint256 positionId) external view returns (Position memory);
    function getHealthFactor(uint256 positionId) external view returns (uint256);
    function isLiquidatable(uint256 positionId) external view returns (bool);
}

/**
 * @title ILiquidationEngine
 * @notice Interface for the liquidation engine contract
 */
interface ILiquidationEngine {
    struct LiquidationParams {
        uint256 positionId;
        uint256 debtToRepay;
        uint256 collateralToReceive;
        uint256 liquidationPenalty;
    }

    function liquidate(uint256 positionId) external returns (uint256 collateralReceived);
    function partialLiquidate(uint256 positionId, uint256 debtAmount) external returns (uint256 collateralReceived);
    function calculateLiquidation(uint256 positionId) external view returns (LiquidationParams memory);
    function getLiquidationBonus() external view returns (uint256);
}

/**
 * @title IPriceAggregator
 * @notice Interface for aggregating prices from multiple sources
 */
interface IPriceAggregator {
    function getAggregatedPrice(bytes32 symbol) external view returns (uint256 price, uint256 confidence);
    function addPriceSource(bytes32 symbol, address source, uint8 weight) external;
    function removePriceSource(bytes32 symbol, address source) external;
}

/**
 * @title IKeeperOracle
 * @notice Interface for the keeper-updated oracle
 */
interface IKeeperOracle {
    function updatePrice(bytes32 symbol, uint256 price, uint256 timestamp) external;
    function updatePrices(bytes32[] calldata symbols, uint256[] calldata prices, uint256 timestamp) external;
    function getPrice(bytes32 symbol) external view returns (uint256 price, uint256 timestamp);
    function isStale(bytes32 symbol) external view returns (bool);
}
