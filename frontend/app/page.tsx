"use client";

import { ConnectButton } from "@rainbow-me/rainbowkit";
import { useAccount, useBalance } from "wagmi";
import { useState } from "react";
import { Header } from "@/components/Header";
import { StockCard } from "@/components/StockCard";
import { PositionsPanel } from "@/components/PositionsPanel";
import { MintModal } from "@/components/MintModal";
import { US_STOCKS, BRAZIL_STOCKS } from "@/lib/wagmi";

// Mock stock data - in production would come from oracle
const mockStockData: Record<
  string,
  { price: number; change: number; volume: string }
> = {
  AAPL: { price: 175.23, change: 1.24, volume: "52.3M" },
  MSFT: { price: 420.15, change: -0.87, volume: "28.1M" },
  GOOGL: { price: 140.52, change: 2.15, volume: "23.7M" },
  AMZN: { price: 185.67, change: 0.92, volume: "45.2M" },
  NVDA: { price: 495.8, change: 3.45, volume: "89.4M" },
  META: { price: 505.12, change: -1.23, volume: "18.9M" },
  TSLA: { price: 252.34, change: -2.15, volume: "112.5M" },
  JPM: { price: 195.78, change: 0.56, volume: "8.2M" },
  V: { price: 285.45, change: 0.34, volume: "5.6M" },
  MA: { price: 475.23, change: 0.87, volume: "3.2M" },
  UNH: { price: 545.67, change: 1.12, volume: "4.1M" },
  HD: { price: 345.89, change: -0.45, volume: "3.8M" },
  PG: { price: 156.34, change: 0.23, volume: "6.7M" },
  JNJ: { price: 158.92, change: -0.12, volume: "5.9M" },
  XOM: { price: 105.67, change: 1.89, volume: "15.3M" },
  WMT: { price: 165.45, change: 0.67, volume: "7.2M" },
  PETR4: { price: 36.85, change: 2.34, volume: "125.6M" },
  VALE3: { price: 67.23, change: -1.56, volume: "89.3M" },
  ITUB4: { price: 32.45, change: 0.89, volume: "45.2M" },
  BBDC4: { price: 13.78, change: 0.45, volume: "67.8M" },
  ABEV3: { price: 12.34, change: -0.34, volume: "34.5M" },
  WEGE3: { price: 35.67, change: 1.23, volume: "12.3M" },
  B3SA3: { price: 11.23, change: 0.56, volume: "78.9M" },
  RENT3: { price: 45.67, change: -0.78, volume: "8.9M" },
  SUZB3: { price: 52.34, change: 1.45, volume: "6.7M" },
  EMBR3: { price: 48.92, change: 2.67, volume: "5.4M" },
  LREN3: { price: 15.67, change: -1.23, volume: "23.4M" },
  RAIL3: { price: 22.34, change: 0.89, volume: "4.5M" },
};

export default function Home() {
  const { address, isConnected } = useAccount();
  const { data: balance } = useBalance({ address });
  const [selectedStock, setSelectedStock] = useState<string | null>(null);
  const [activeTab, setActiveTab] = useState<"us" | "brazil">("us");
  const [showMintModal, setShowMintModal] = useState(false);

  const stocks = activeTab === "us" ? US_STOCKS : BRAZIL_STOCKS;

  return (
    <div className="min-h-screen">
      <Header />

      <main className="container mx-auto px-4 py-8">
        {/* Hero Section */}
        <section className="text-center mb-12">
          <h1 className="text-5xl font-bold mb-4">
            <span className="gradient-text">Synthetic Stocks</span>
          </h1>
          <p className="text-xl text-zinc-400 max-w-2xl mx-auto mb-8">
            Trade US and Brazilian stocks on-chain with crypto collateral.
            Access Apple, Tesla, Petrobras, Vale, and 100+ more.
          </p>

          {!isConnected ? (
            <div className="flex justify-center">
              <ConnectButton />
            </div>
          ) : (
            <div className="flex items-center justify-center gap-4 text-zinc-400">
              <span>Balance: </span>
              <span className="text-white font-mono">
                {balance
                  ? `${parseFloat(balance.formatted).toFixed(4)} ${
                      balance.symbol
                    }`
                  : "0"}
              </span>
            </div>
          )}
        </section>

        {/* Stats Bar */}
        <section className="glass rounded-xl p-6 mb-8">
          <div className="grid grid-cols-2 md:grid-cols-4 gap-6">
            <div className="text-center">
              <p className="text-3xl font-bold gradient-text">100+</p>
              <p className="text-zinc-400 text-sm">Stocks Available</p>
            </div>
            <div className="text-center">
              <p className="text-3xl font-bold text-emerald-400">$12.5M</p>
              <p className="text-zinc-400 text-sm">Total Value Locked</p>
            </div>
            <div className="text-center">
              <p className="text-3xl font-bold text-amber-400">2,847</p>
              <p className="text-zinc-400 text-sm">Active Positions</p>
            </div>
            <div className="text-center">
              <p className="text-3xl font-bold text-indigo-400">150%</p>
              <p className="text-zinc-400 text-sm">Min Collateral Ratio</p>
            </div>
          </div>
        </section>

        {/* Market Tabs */}
        <div className="flex gap-2 mb-6">
          <button
            onClick={() => setActiveTab("us")}
            className={`px-6 py-3 rounded-lg font-medium transition-all ${
              activeTab === "us"
                ? "bg-indigo-600 text-white"
                : "bg-zinc-800 text-zinc-400 hover:bg-zinc-700"
            }`}
          >
            🇺🇸 US Stocks
          </button>
          <button
            onClick={() => setActiveTab("brazil")}
            className={`px-6 py-3 rounded-lg font-medium transition-all ${
              activeTab === "brazil"
                ? "bg-indigo-600 text-white"
                : "bg-zinc-800 text-zinc-400 hover:bg-zinc-700"
            }`}
          >
            🇧🇷 B3 Stocks
          </button>
        </div>

        {/* Stocks Grid */}
        <section className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 gap-4 mb-8">
          {stocks.map((symbol) => {
            const data = mockStockData[symbol] || {
              price: 100,
              change: 0,
              volume: "0",
            };
            return (
              <StockCard
                key={symbol}
                symbol={symbol}
                price={data.price}
                change={data.change}
                volume={data.volume}
                isConnected={isConnected}
                onMint={() => {
                  setSelectedStock(symbol);
                  setShowMintModal(true);
                }}
              />
            );
          })}
        </section>

        {/* Positions Panel (only show if connected) */}
        {isConnected && <PositionsPanel />}
      </main>

      {/* Mint Modal */}
      {showMintModal && selectedStock && (
        <MintModal
          symbol={selectedStock}
          price={mockStockData[selectedStock]?.price || 100}
          onClose={() => {
            setShowMintModal(false);
            setSelectedStock(null);
          }}
        />
      )}

      {/* Footer */}
      <footer className="border-t border-zinc-800 mt-12">
        <div className="container mx-auto px-4 py-8">
          <div className="flex flex-col md:flex-row justify-between items-center gap-4">
            <div className="text-zinc-400 text-sm">
              © 2024 Synth Stocks. Built on Base.
            </div>
            <div className="flex gap-6 text-zinc-400 text-sm">
              <a href="#" className="hover:text-white transition-colors">
                Docs
              </a>
              <a href="#" className="hover:text-white transition-colors">
                GitHub
              </a>
              <a href="#" className="hover:text-white transition-colors">
                Discord
              </a>
              <a href="#" className="hover:text-white transition-colors">
                Twitter
              </a>
            </div>
          </div>
        </div>
      </footer>
    </div>
  );
}
