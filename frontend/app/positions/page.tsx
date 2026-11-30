"use client";

import { Header } from "@/components/Header";
import { PositionsPanel } from "@/components/PositionsPanel";
import { useAccount } from "wagmi";
import { ConnectButton } from "@rainbow-me/rainbowkit";

export default function PositionsPage() {
  const { isConnected } = useAccount();

  return (
    <div className="min-h-screen">
      <Header />

      <main className="container mx-auto px-4 py-8">
        {/* Page Header */}
        <section className="mb-8">
          <h1 className="text-4xl font-bold mb-2">
            <span className="gradient-text">Your Positions</span>
          </h1>
          <p className="text-zinc-400">
            Manage your synthetic stock positions, add collateral, or close
            positions.
          </p>
        </section>

        {!isConnected ? (
          <div className="card text-center py-16">
            <div className="w-20 h-20 rounded-full bg-gradient-to-br from-indigo-500 to-purple-600 flex items-center justify-center mx-auto mb-6">
              <span className="text-3xl">🔗</span>
            </div>
            <h2 className="text-2xl font-bold mb-3">Connect Your Wallet</h2>
            <p className="text-zinc-400 mb-6 max-w-md mx-auto">
              Connect your wallet to view and manage your synthetic stock
              positions.
            </p>
            <div className="flex justify-center">
              <ConnectButton />
            </div>
          </div>
        ) : (
          <PositionsPanel />
        )}
      </main>
    </div>
  );
}
