"use client";

import { useState } from "react";
import { useAccount, useBalance } from "wagmi";

interface MintModalProps {
  symbol: string;
  price: number;
  onClose: () => void;
}

export function MintModal({ symbol, price, onClose }: MintModalProps) {
  const { address } = useAccount();
  const { data: balance } = useBalance({ address });

  const [collateralAmount, setCollateralAmount] = useState("");
  const [mintAmount, setMintAmount] = useState("");
  const [isProcessing, setIsProcessing] = useState(false);

  const isBrazilian = symbol.match(/\d$/);
  const currency = isBrazilian ? "R$" : "$";
  const minCollateralRatio = isBrazilian ? 1.75 : 1.5; // Higher for volatile stocks

  // Calculate synthetic amount based on collateral
  const ethPrice = 3000; // Mock ETH price
  const collateralValue = parseFloat(collateralAmount || "0") * ethPrice;
  const maxMintValue = collateralValue / minCollateralRatio;
  const maxMintAmount = maxMintValue / price;

  // Calculate health factor
  const mintValue = parseFloat(mintAmount || "0") * price;
  const healthFactor =
    mintValue > 0
      ? (collateralValue / (mintValue * minCollateralRatio)) *
        minCollateralRatio
      : 0;

  const handleMint = async () => {
    setIsProcessing(true);
    // In production, would call the contract
    await new Promise((resolve) => setTimeout(resolve, 2000));
    setIsProcessing(false);
    onClose();
  };

  const getHealthColor = () => {
    if (healthFactor >= 1.5) return "text-emerald-400";
    if (healthFactor >= 1.2) return "text-yellow-400";
    return "text-red-400";
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center">
      {/* Backdrop */}
      <div
        className="absolute inset-0 bg-black/80 backdrop-blur-sm"
        onClick={onClose}
      />

      {/* Modal */}
      <div className="relative glass rounded-2xl p-8 max-w-lg w-full mx-4 animate-in fade-in zoom-in duration-200">
        {/* Header */}
        <div className="flex items-center justify-between mb-6">
          <div>
            <h2 className="text-2xl font-bold">Mint s{symbol}</h2>
            <p className="text-zinc-400">Create synthetic {symbol} tokens</p>
          </div>
          <button
            onClick={onClose}
            className="w-10 h-10 rounded-lg bg-zinc-800 hover:bg-zinc-700 flex items-center justify-center transition-colors"
          >
            ✕
          </button>
        </div>

        {/* Current Price */}
        <div className="bg-zinc-800/50 rounded-xl p-4 mb-6">
          <div className="flex items-center justify-between">
            <span className="text-zinc-400">Current Price</span>
            <span className="text-2xl font-bold font-mono">
              {currency}
              {price.toFixed(2)}
            </span>
          </div>
        </div>

        {/* Collateral Input */}
        <div className="mb-4">
          <label className="block text-sm text-zinc-400 mb-2">
            Collateral Amount (ETH)
          </label>
          <div className="relative">
            <input
              type="number"
              value={collateralAmount}
              onChange={(e) => setCollateralAmount(e.target.value)}
              placeholder="0.0"
              className="input w-full pr-20"
            />
            <button
              onClick={() => setCollateralAmount(balance?.formatted || "0")}
              className="absolute right-2 top-1/2 -translate-y-1/2 text-indigo-400 text-sm hover:text-indigo-300"
            >
              MAX
            </button>
          </div>
          <p className="text-zinc-500 text-sm mt-1">
            Balance: {balance ? parseFloat(balance.formatted).toFixed(4) : "0"}{" "}
            ETH
          </p>
        </div>

        {/* Mint Amount Input */}
        <div className="mb-6">
          <label className="block text-sm text-zinc-400 mb-2">
            Synthetic Amount (s{symbol})
          </label>
          <div className="relative">
            <input
              type="number"
              value={mintAmount}
              onChange={(e) => setMintAmount(e.target.value)}
              placeholder="0.0"
              className="input w-full pr-20"
            />
            <button
              onClick={() => setMintAmount(maxMintAmount.toFixed(4))}
              className="absolute right-2 top-1/2 -translate-y-1/2 text-indigo-400 text-sm hover:text-indigo-300"
            >
              MAX
            </button>
          </div>
          <p className="text-zinc-500 text-sm mt-1">
            Max mintable: {maxMintAmount.toFixed(4)} s{symbol}
          </p>
        </div>

        {/* Position Summary */}
        <div className="bg-zinc-800/50 rounded-xl p-4 mb-6 space-y-3">
          <div className="flex justify-between text-sm">
            <span className="text-zinc-400">Collateral Value</span>
            <span className="font-mono">
              ${collateralValue.toLocaleString()}
            </span>
          </div>
          <div className="flex justify-between text-sm">
            <span className="text-zinc-400">Synthetic Value</span>
            <span className="font-mono">
              {currency}
              {mintValue.toFixed(2)}
            </span>
          </div>
          <div className="flex justify-between text-sm">
            <span className="text-zinc-400">Minimum Collateral Ratio</span>
            <span className="font-mono">
              {(minCollateralRatio * 100).toFixed(0)}%
            </span>
          </div>
          <div className="border-t border-zinc-700 pt-3 flex justify-between">
            <span className="text-zinc-400">Health Factor</span>
            <span className={`font-bold ${getHealthColor()}`}>
              {healthFactor > 0 ? healthFactor.toFixed(2) : "—"}
            </span>
          </div>
        </div>

        {/* Warning */}
        {healthFactor > 0 && healthFactor < 1.2 && (
          <div className="bg-red-500/10 border border-red-500/30 rounded-xl p-4 mb-6">
            <p className="text-red-400 text-sm">
              ⚠️ Low health factor. Your position may be liquidated if the stock
              price increases.
            </p>
          </div>
        )}

        {/* Action Buttons */}
        <div className="flex gap-3">
          <button onClick={onClose} className="btn-secondary flex-1">
            Cancel
          </button>
          <button
            onClick={handleMint}
            disabled={
              !collateralAmount ||
              !mintAmount ||
              healthFactor < 1 ||
              isProcessing
            }
            className={`flex-1 py-3 rounded-lg font-bold transition-all ${
              !collateralAmount ||
              !mintAmount ||
              healthFactor < 1 ||
              isProcessing
                ? "bg-zinc-700 text-zinc-400 cursor-not-allowed"
                : "bg-gradient-to-r from-indigo-600 to-purple-600 hover:from-indigo-500 hover:to-purple-500 text-white"
            }`}
          >
            {isProcessing ? (
              <span className="flex items-center justify-center gap-2">
                <span className="w-4 h-4 border-2 border-white/30 border-t-white rounded-full animate-spin" />
                Processing...
              </span>
            ) : (
              `Mint s${symbol}`
            )}
          </button>
        </div>
      </div>
    </div>
  );
}
