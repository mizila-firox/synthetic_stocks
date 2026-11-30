"use client";

import { Header } from "@/components/Header";
import { useState } from "react";

// Mock liquidatable positions
const mockLiquidations = [
  {
    id: "liq-1",
    owner: "0x1234...5678",
    symbol: "TSLA",
    syntheticAmount: "12.5",
    collateral: "2.1 ETH",
    healthFactor: 0.92,
    discount: "5%",
    value: "$3,150",
  },
  {
    id: "liq-2",
    owner: "0xabcd...efgh",
    symbol: "NVDA",
    syntheticAmount: "8.0",
    collateral: "1.8 ETH",
    healthFactor: 0.87,
    discount: "7%",
    value: "$3,966",
  },
  {
    id: "liq-3",
    owner: "0x9876...4321",
    symbol: "PETR4",
    syntheticAmount: "150",
    collateral: "0.35 ETH",
    healthFactor: 0.95,
    discount: "4%",
    value: "$5,528",
  },
];

export default function LiquidationsPage() {
  const [isLiquidating, setIsLiquidating] = useState<string | null>(null);

  const handleLiquidate = async (id: string) => {
    setIsLiquidating(id);
    // Mock liquidation process
    await new Promise((resolve) => setTimeout(resolve, 2000));
    setIsLiquidating(null);
  };

  return (
    <div className="min-h-screen">
      <Header />

      <main className="container mx-auto px-4 py-8">
        {/* Page Header */}
        <section className="mb-8">
          <h1 className="text-4xl font-bold mb-2">
            <span className="gradient-text">Liquidations</span>
          </h1>
          <p className="text-zinc-400">
            Earn rewards by liquidating under-collateralized positions.
          </p>
        </section>

        {/* Stats */}
        <section className="glass rounded-xl p-6 mb-8">
          <div className="grid grid-cols-2 md:grid-cols-4 gap-6">
            <div className="text-center">
              <p className="text-3xl font-bold text-red-400">
                {mockLiquidations.length}
              </p>
              <p className="text-zinc-400 text-sm">At Risk</p>
            </div>
            <div className="text-center">
              <p className="text-3xl font-bold text-amber-400">$12,644</p>
              <p className="text-zinc-400 text-sm">Total Value</p>
            </div>
            <div className="text-center">
              <p className="text-3xl font-bold text-emerald-400">5-10%</p>
              <p className="text-zinc-400 text-sm">Discount Range</p>
            </div>
            <div className="text-center">
              <p className="text-3xl font-bold text-indigo-400">24</p>
              <p className="text-zinc-400 text-sm">Liquidated Today</p>
            </div>
          </div>
        </section>

        {/* How It Works */}
        <section className="card mb-8">
          <h2 className="text-xl font-bold mb-4">How Liquidations Work</h2>
          <div className="grid md:grid-cols-3 gap-6">
            <div className="bg-zinc-800/50 rounded-xl p-4">
              <div className="w-10 h-10 rounded-full bg-indigo-500/20 text-indigo-400 flex items-center justify-center mb-3 font-bold">
                1
              </div>
              <h3 className="font-bold mb-2">Monitor Positions</h3>
              <p className="text-zinc-400 text-sm">
                Positions with health factor below 1.0 become eligible for
                liquidation.
              </p>
            </div>
            <div className="bg-zinc-800/50 rounded-xl p-4">
              <div className="w-10 h-10 rounded-full bg-indigo-500/20 text-indigo-400 flex items-center justify-center mb-3 font-bold">
                2
              </div>
              <h3 className="font-bold mb-2">Execute Liquidation</h3>
              <p className="text-zinc-400 text-sm">
                Repay the synthetic debt and receive the collateral at a
                discount.
              </p>
            </div>
            <div className="bg-zinc-800/50 rounded-xl p-4">
              <div className="w-10 h-10 rounded-full bg-indigo-500/20 text-indigo-400 flex items-center justify-center mb-3 font-bold">
                3
              </div>
              <h3 className="font-bold mb-2">Earn Rewards</h3>
              <p className="text-zinc-400 text-sm">
                Keep the discount as profit for helping maintain protocol
                health.
              </p>
            </div>
          </div>
        </section>

        {/* Liquidatable Positions */}
        <section>
          <div className="flex items-center justify-between mb-6">
            <h2 className="text-2xl font-bold">Liquidatable Positions</h2>
            <span className="badge badge-danger">
              {mockLiquidations.length} Available
            </span>
          </div>

          {mockLiquidations.length === 0 ? (
            <div className="card text-center py-12">
              <p className="text-zinc-400 text-lg mb-2">
                No positions to liquidate
              </p>
              <p className="text-zinc-500">All positions are healthy</p>
            </div>
          ) : (
            <div className="card overflow-hidden">
              <table className="w-full">
                <thead>
                  <tr className="border-b border-zinc-800 text-zinc-400 text-sm">
                    <th className="text-left py-4 px-4">Position</th>
                    <th className="text-right py-4 px-4">Synthetic</th>
                    <th className="text-right py-4 px-4">Collateral</th>
                    <th className="text-right py-4 px-4">Health</th>
                    <th className="text-right py-4 px-4">Discount</th>
                    <th className="text-right py-4 px-4">Action</th>
                  </tr>
                </thead>
                <tbody>
                  {mockLiquidations.map((position) => (
                    <tr key={position.id} className="table-row">
                      <td className="py-4 px-4">
                        <div className="flex items-center gap-3">
                          <div className="w-10 h-10 rounded-full bg-gradient-to-br from-red-500 to-orange-600 flex items-center justify-center font-bold">
                            {position.symbol.slice(0, 2)}
                          </div>
                          <div>
                            <p className="font-bold">s{position.symbol}</p>
                            <p className="text-zinc-500 text-sm">
                              {position.owner}
                            </p>
                          </div>
                        </div>
                      </td>
                      <td className="py-4 px-4 text-right font-mono">
                        {position.syntheticAmount}
                      </td>
                      <td className="py-4 px-4 text-right font-mono">
                        {position.collateral}
                      </td>
                      <td className="py-4 px-4 text-right">
                        <span className="badge badge-danger">
                          {position.healthFactor.toFixed(2)}
                        </span>
                      </td>
                      <td className="py-4 px-4 text-right">
                        <span className="text-emerald-400 font-bold">
                          {position.discount}
                        </span>
                      </td>
                      <td className="py-4 px-4 text-right">
                        <button
                          onClick={() => handleLiquidate(position.id)}
                          disabled={isLiquidating === position.id}
                          className="btn-danger text-sm px-4 py-2"
                        >
                          {isLiquidating === position.id ? (
                            <span className="flex items-center gap-2">
                              <span className="w-3 h-3 border-2 border-white/30 border-t-white rounded-full animate-spin" />
                              Liquidating...
                            </span>
                          ) : (
                            "Liquidate"
                          )}
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>
      </main>
    </div>
  );
}
