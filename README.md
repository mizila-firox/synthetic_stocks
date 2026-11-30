# Synthetic Stocks Protocol

A comprehensive synthetic stocks platform enabling the creation and trading of synthetic representations of US and Brazilian stocks on EVM-compatible chains and Solana.

## 🌟 Features

- **Complete Stock Coverage**: 4,000+ US stocks (NYSE/NASDAQ) and 500+ Brazilian B3 stocks
- **Dual Blockchain**: EVM (Solidity/Foundry) + Solana (Rust/Anchor) implementations
- **Multi-Oracle Support**: Chainlink, Pyth Network, and custom Keeper oracles
- **Collateralized Minting**: Overcollateralized synthetic token creation
- **Liquidation Engine**: Automated position health monitoring and liquidation
- **Off-Chain Services**: Price aggregation, keeper bots, and indexing

## 📁 Project Structure

```
synths-stocks/
├── contracts/                  # EVM Smart Contracts (Solidity)
│   ├── src/
│   │   ├── core/              # Core contracts
│   │   │   ├── StockRegistry.sol
│   │   │   ├── SyntheticToken.sol
│   │   │   ├── CollateralVault.sol
│   │   │   └── LiquidationEngine.sol
│   │   ├── oracles/           # Oracle integrations
│   │   │   ├── OracleRouter.sol
│   │   │   └── KeeperOracle.sol
│   │   ├── markets/           # Market controllers
│   │   │   └── Markets.sol
│   │   ├── libraries/         # Shared libraries
│   │   └── interfaces/        # Contract interfaces
│   ├── script/                # Deployment scripts
│   └── test/                  # Foundry tests
│
├── solana/                    # Solana Programs (Rust/Anchor)
│   ├── programs/
│   │   ├── stock_registry/
│   │   ├── synth_factory/
│   │   ├── collateral_vault/
│   │   ├── price_oracle/
│   │   └── liquidation_engine/
│   └── tests/
│
├── services/                  # Off-chain Services (TypeScript)
│   ├── src/
│   │   ├── aggregator/       # Price aggregation
│   │   ├── keeper/           # Keeper bots
│   │   └── types/            # TypeScript types
│   └── package.json
│
└── data/                      # Stock data & configurations
    ├── stocks/
    │   ├── us_stocks.json
    │   └── brazil_stocks.json
    └── oracles/
```

## 🚀 Quick Start

### Prerequisites

- Node.js 18+
- Rust 1.75+
- Foundry (for EVM)
- Anchor CLI (for Solana)
- Redis (for price caching)

### EVM Development

```bash
# Install dependencies
cd contracts
forge install

# Build contracts
forge build

# Run tests
forge test

# Deploy to testnet
forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast
```

### Solana Development

```bash
# Install dependencies
cd solana
anchor build

# Run tests
anchor test

# Deploy to devnet
anchor deploy --provider.cluster devnet
```

### Off-Chain Services

```bash
# Install dependencies
cd services
npm install

# Start price aggregator
npm run aggregator

# Start EVM keeper
npm run keeper:evm
```

## 📊 Supported Stocks

### US Stocks (NYSE + NASDAQ)

- Top 50 mega-cap stocks with Pyth oracle support
- Full coverage of S&P 500 and NASDAQ-100
- All NYSE (~1,925) and NASDAQ (~3,358) listed securities

### Brazilian B3 Stocks

- Full Ibovespa coverage (~70 stocks)
- All B3 listed securities (~500)
- BDRs (Brazilian Depositary Receipts)

## 🔮 Oracle Strategy

| Source        | Coverage             | Update Frequency | Use Case                   |
| ------------- | -------------------- | ---------------- | -------------------------- |
| Pyth Network  | Major US equities    | Real-time        | Primary for top 50 stocks  |
| Chainlink     | Limited (~20 stocks) | Aggregated       | Secondary source           |
| Keeper Oracle | All stocks           | 1-minute         | Fallback for full coverage |

## 🏗️ Architecture

```
User → CollateralVault → SyntheticToken (ERC-20/SPL)
           ↓
      OracleRouter ← Pyth/Chainlink/Keeper
           ↓
    LiquidationEngine
```

### Key Contracts

1. **StockRegistry**: Central registry of all stocks and their configurations
2. **OracleRouter**: Multi-source price aggregation with fallback logic
3. **CollateralVault**: Manages deposits and synthetic token minting
4. **SyntheticToken**: ERC-20/SPL tokens representing synthetic stocks
5. **LiquidationEngine**: Monitors and executes liquidations

## 💰 Collateralization

- **Minimum Ratio**: 150% (configurable per stock)
- **Liquidation Threshold**: 120%
- **Liquidation Bonus**: 5% for liquidators
- **Accepted Collateral**: ETH, WETH, USDC (EVM) | SOL, USDC (Solana)

## 🔐 Security

- Reentrancy guards on all state-changing functions
- Access control with role-based permissions
- Oracle staleness checks (max 1 hour)
- Price deviation alerts (>5% triggers warning)
- Emergency pause functionality
- Multi-sig admin controls (recommended)

## 📈 API Integrations

### Price Data Sources

- **Alpha Vantage**: US stocks (rate limited)
- **Yahoo Finance**: Global coverage (unofficial)
- **Polygon.io**: Real-time with subscription

### On-Chain Oracles

- **Pyth Network**: Cross-chain, sub-second updates
- **Chainlink**: Industry-standard price feeds

## 🛠️ Development

### Running Tests

```bash
# EVM tests
forge test -vvv

# Solana tests
anchor test

# Service tests
cd services && npm test
```

### Gas Optimization

The EVM contracts are optimized for gas efficiency:

- Batch operations for stock registration
- Efficient storage patterns
- Minimal external calls

### Devnet/Testnet Deployments

| Chain    | Network | Status |
| -------- | ------- | ------ |
| Base     | Sepolia | Ready  |
| Polygon  | Amoy    | Ready  |
| Arbitrum | Sepolia | Ready  |
| Solana   | Devnet  | Ready  |

## 📄 License

MIT License - see [LICENSE](LICENSE) for details.

## 🤝 Contributing

Contributions welcome! Please read our contributing guidelines first.

## ⚠️ Disclaimer

This software is experimental and provided as-is. Use at your own risk. Not financial advice.
