"use client";

import { ConnectButton } from "@rainbow-me/rainbowkit";
import Link from "next/link";

export function Header() {
  return (
    <header className="border-b border-zinc-800 bg-zinc-950/80 backdrop-blur-xl sticky top-0 z-50">
      <div className="container mx-auto px-4 py-4">
        <div className="flex items-center justify-between">
          {/* Logo */}
          <Link href="/" className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-lg bg-gradient-to-br from-indigo-500 to-purple-600 flex items-center justify-center">
              <span className="text-white font-bold text-xl">S</span>
            </div>
            <span className="font-bold text-xl hidden sm:block">
              Synth Stocks
            </span>
          </Link>

          {/* Navigation */}
          <nav className="hidden md:flex items-center gap-6">
            <Link
              href="/"
              className="text-zinc-400 hover:text-white transition-colors font-medium"
            >
              Markets
            </Link>
            <Link
              href="/positions"
              className="text-zinc-400 hover:text-white transition-colors font-medium"
            >
              Positions
            </Link>
            <Link
              href="/liquidations"
              className="text-zinc-400 hover:text-white transition-colors font-medium"
            >
              Liquidations
            </Link>
            <Link
              href="/documentation"
              className="text-zinc-400 hover:text-white transition-colors font-medium"
            >
              Docs
            </Link>
          </nav>

          {/* Wallet Button */}
          <ConnectButton
            chainStatus="icon"
            accountStatus={{
              smallScreen: "avatar",
              largeScreen: "full",
            }}
            showBalance={{
              smallScreen: false,
              largeScreen: true,
            }}
          />
        </div>
      </div>
    </header>
  );
}
