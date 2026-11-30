"use client";

import { Header } from "@/components/Header";
import { useState } from "react";

const docSections = [
  {
    id: "overview",
    title: "Overview",
    content: `
Synth Stocks is a decentralized protocol that enables users to mint and trade synthetic versions of US and Brazilian stocks on-chain. 
These synthetic assets track the price of their underlying stocks using oracle price feeds, allowing users to gain exposure to traditional 
markets without leaving the crypto ecosystem.

**Key Features:**
- **Multi-chain support**: Deploy and trade on Base, Polygon, and Arbitrum
- **Over-collateralized positions**: Maintain 150%+ collateral ratio for stability
- **Real-time pricing**: Chainlink oracles provide accurate, tamper-proof price feeds
- **Liquidation protection**: Add collateral anytime to avoid liquidation
    `,
  },
  {
    id: "getting-started",
    title: "Getting Started",
    content: `
### Step 1: Connect Your Wallet
Click the "Connect Wallet" button in the top right corner. We support MetaMask, WalletConnect, and other popular wallets.

### Step 2: Get ETH on Base
You'll need ETH on Base network to use as collateral. Bridge from Ethereum mainnet or other supported chains.

### Step 3: Mint Synthetic Stocks
1. Browse available stocks in the Markets section
2. Click "Mint Synthetic" on your chosen stock
3. Deposit collateral (minimum 150% of synthetic value)
4. Confirm the transaction in your wallet

### Step 4: Manage Your Position
Monitor your health factor and add collateral if needed. Close positions anytime by burning synthetic tokens.
    `,
  },
  {
    id: "collateralization",
    title: "Collateralization",
    content: `
### Minimum Collateral Ratios
- **US Stocks**: 150% minimum collateral ratio
- **Brazilian Stocks**: 175% minimum collateral ratio (higher volatility)

### Health Factor
Your health factor indicates position safety:
- **> 1.5**: Safe (green)
- **1.2 - 1.5**: At risk (yellow)
- **< 1.2**: Danger zone (red)
- **< 1.0**: Eligible for liquidation

### Adding Collateral
You can add collateral anytime to improve your health factor. Go to the Positions page and click "Add Collateral" on any position.

### Supported Collateral Types
Currently we support ETH as collateral. More assets (USDC, WBTC) coming soon.
    `,
  },
  {
    id: "liquidations",
    title: "Liquidations",
    content: `
### How Liquidations Work
When a position's health factor drops below 1.0, it becomes eligible for liquidation. Liquidators can repay the debt and claim the collateral at a discount.

### Liquidation Penalty
- **Standard positions**: 5% discount to liquidators
- **High-risk positions**: Up to 10% discount

### Becoming a Liquidator
1. Navigate to the Liquidations page
2. Browse positions with health factor < 1.0
3. Click "Liquidate" and repay the debt
4. Receive collateral at a discount

### Avoiding Liquidation
- Monitor your health factor regularly
- Set up alerts for when health factor drops below 1.5
- Keep extra collateral on hand for emergencies
    `,
  },
  {
    id: "oracles",
    title: "Price Oracles",
    content: `
### Oracle Infrastructure
We use Chainlink price feeds to ensure accurate, tamper-proof pricing for all synthetic assets.

### Price Update Frequency
- Prices update when deviation exceeds 0.5%
- Maximum staleness: 1 hour
- Multiple data sources for reliability

### Supported Price Feeds
- All major US stocks (AAPL, MSFT, GOOGL, etc.)
- Brazilian B3 stocks (PETR4, VALE3, ITUB4, etc.)
- Cross-chain price consistency

### Oracle Security
- Decentralized node operators
- Cryptographic signatures
- On-chain verification
    `,
  },
  {
    id: "security",
    title: "Security",
    content: `
### Smart Contract Security
- Audited by leading security firms
- Time-locked upgrades with governance
- Bug bounty program active

### Best Practices
1. **Never share your private key or seed phrase**
2. Keep your health factor above 1.5 for safety
3. Use hardware wallets for large positions
4. Verify contract addresses before interacting

### Emergency Procedures
In case of oracle failure or extreme volatility:
- Circuit breakers pause minting/liquidations
- Governance can trigger emergency shutdown
- User funds remain safe in all scenarios
    `,
  },
];

export default function DocsPage() {
  const [activeSection, setActiveSection] = useState("overview");

  const currentSection = docSections.find((s) => s.id === activeSection);

  return (
    <div className="min-h-screen">
      <Header />

      <main className="container mx-auto px-4 py-8">
        {/* Page Header */}
        <section className="mb-8">
          <h1 className="text-4xl font-bold mb-2">
            <span className="gradient-text">Documentation</span>
          </h1>
          <p className="text-zinc-400">
            Learn how to use Synth Stocks to trade synthetic assets on-chain.
          </p>
        </section>

        <div className="flex flex-col md:flex-row gap-8">
          {/* Sidebar */}
          <aside className="md:w-64 flex-shrink-0">
            <nav className="card sticky top-24">
              <ul className="space-y-1">
                {docSections.map((section) => (
                  <li key={section.id}>
                    <button
                      onClick={() => setActiveSection(section.id)}
                      className={`w-full text-left px-4 py-2 rounded-lg transition-colors ${
                        activeSection === section.id
                          ? "bg-indigo-600 text-white"
                          : "text-zinc-400 hover:text-white hover:bg-zinc-800"
                      }`}
                    >
                      {section.title}
                    </button>
                  </li>
                ))}
              </ul>
            </nav>
          </aside>

          {/* Content */}
          <div className="flex-1">
            <article className="card">
              <h2 className="text-2xl font-bold mb-6">
                {currentSection?.title}
              </h2>
              <div className="prose prose-invert max-w-none">
                {currentSection?.content.split("\n").map((line, i) => {
                  if (line.startsWith("### ")) {
                    return (
                      <h3
                        key={i}
                        className="text-xl font-bold mt-6 mb-3 text-white"
                      >
                        {line.replace("### ", "")}
                      </h3>
                    );
                  }
                  if (line.startsWith("**") && line.endsWith("**")) {
                    return (
                      <p key={i} className="font-bold text-white my-2">
                        {line.replace(/\*\*/g, "")}
                      </p>
                    );
                  }
                  if (line.startsWith("- ")) {
                    return (
                      <li key={i} className="text-zinc-300 ml-4 list-disc">
                        {line.replace("- ", "").replace(/\*\*/g, "")}
                      </li>
                    );
                  }
                  if (line.match(/^\d+\. /)) {
                    return (
                      <li key={i} className="text-zinc-300 ml-4 list-decimal">
                        {line.replace(/^\d+\. /, "").replace(/\*\*/g, "")}
                      </li>
                    );
                  }
                  if (line.trim()) {
                    return (
                      <p key={i} className="text-zinc-300 my-3">
                        {line}
                      </p>
                    );
                  }
                  return null;
                })}
              </div>
            </article>

            {/* Quick Links */}
            <div className="grid md:grid-cols-2 gap-4 mt-6">
              <a
                href="https://github.com"
                target="_blank"
                rel="noopener noreferrer"
                className="card card-hover flex items-center gap-4"
              >
                <div className="w-12 h-12 rounded-full bg-zinc-800 flex items-center justify-center text-xl">
                  📦
                </div>
                <div>
                  <p className="font-bold">GitHub</p>
                  <p className="text-zinc-400 text-sm">View source code</p>
                </div>
              </a>
              <a
                href="https://discord.gg"
                target="_blank"
                rel="noopener noreferrer"
                className="card card-hover flex items-center gap-4"
              >
                <div className="w-12 h-12 rounded-full bg-zinc-800 flex items-center justify-center text-xl">
                  💬
                </div>
                <div>
                  <p className="font-bold">Discord</p>
                  <p className="text-zinc-400 text-sm">Join the community</p>
                </div>
              </a>
            </div>
          </div>
        </div>
      </main>
    </div>
  );
}
