# Synth Stocks Frontend

A Next.js 15 frontend for trading synthetic stocks on-chain.

## Features

- 🔐 **Wallet Connection** - RainbowKit integration supporting MetaMask, WalletConnect, Coinbase Wallet
- 📊 **Stock Markets** - Browse US (NASDAQ/NYSE) and Brazilian (B3) stocks
- 💰 **Mint Synthetics** - Deposit collateral to mint synthetic stock tokens
- 📈 **Position Management** - Track your positions, health factors, and collateral
- 🌙 **Dark Theme** - Beautiful dark mode UI with glass morphism

## Getting Started

```bash
# Install dependencies
npm install

# Set environment variables
cp .env.example .env.local
# Edit .env.local with your WalletConnect project ID

# Run development server
npm run dev
```

Open [http://localhost:3000](http://localhost:3000)

## Environment Variables

```
NEXT_PUBLIC_WALLETCONNECT_PROJECT_ID=your_project_id
```

## Stack

- **Framework**: Next.js 15 (App Router)
- **Wallet**: RainbowKit + wagmi + viem
- **Styling**: Tailwind CSS v4
- **State**: React Query + wagmi hooks

## Project Structure

```
frontend/
├── app/
│   ├── layout.tsx      # Root layout with providers
│   ├── page.tsx        # Main markets page
│   ├── providers.tsx   # RainbowKit + Wagmi providers
│   └── globals.css     # Global styles
├── components/
│   ├── Header.tsx      # Navigation header
│   ├── StockCard.tsx   # Stock display card
│   ├── PositionsPanel.tsx  # User positions
│   └── MintModal.tsx   # Minting interface
└── lib/
    └── wagmi.ts        # Wagmi configuration
```
