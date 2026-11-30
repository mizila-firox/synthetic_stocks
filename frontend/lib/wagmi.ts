"use client";

import { getDefaultConfig } from "@rainbow-me/rainbowkit";
import { mainnet, base, baseSepolia, polygon, arbitrum } from "wagmi/chains";

export const config = getDefaultConfig({
  appName: "Synth Stocks",
  projectId:
    process.env.NEXT_PUBLIC_WALLETCONNECT_PROJECT_ID || "demo-project-id",
  chains: [base, baseSepolia, mainnet, polygon, arbitrum],
  ssr: true,
});

// Contract addresses for each chain
export const CONTRACTS = {
  [baseSepolia.id]: {
    stockRegistry: "0x0000000000000000000000000000000000000000",
    oracleRouter: "0x0000000000000000000000000000000000000000",
    collateralVault: "0x0000000000000000000000000000000000000000",
    liquidationEngine: "0x0000000000000000000000000000000000000000",
    syntheticTokenFactory: "0x0000000000000000000000000000000000000000",
  },
  [base.id]: {
    stockRegistry: "0x0000000000000000000000000000000000000000",
    oracleRouter: "0x0000000000000000000000000000000000000000",
    collateralVault: "0x0000000000000000000000000000000000000000",
    liquidationEngine: "0x0000000000000000000000000000000000000000",
    syntheticTokenFactory: "0x0000000000000000000000000000000000000000",
  },
} as const;

// Stock symbols
export const US_STOCKS = [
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
  "XOM",
  "WMT",
];

export const BRAZIL_STOCKS = [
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
  "LREN3",
  "RAIL3",
];
