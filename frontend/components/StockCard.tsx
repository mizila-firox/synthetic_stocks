"use client";

interface StockCardProps {
  symbol: string;
  price: number;
  change: number;
  volume: string;
  isConnected: boolean;
  onMint: () => void;
}

export function StockCard({
  symbol,
  price,
  change,
  volume,
  isConnected,
  onMint,
}: StockCardProps) {
  const isPositive = change >= 0;
  const changePercent = ((change / price) * 100).toFixed(2);

  // Determine exchange and currency
  const isBrazilian = symbol.match(/\d$/);
  const currency = isBrazilian ? "R$" : "$";
  const exchange = isBrazilian ? "B3" : symbol.length <= 4 ? "NASDAQ" : "NYSE";

  return (
    <div className="card card-hover group">
      <div className="flex items-start justify-between mb-4">
        <div>
          <div className="flex items-center gap-2">
            <h3 className="text-xl font-bold">{symbol}</h3>
            <span className="badge badge-info">{exchange}</span>
          </div>
          <p className="text-zinc-500 text-sm">s{symbol}</p>
        </div>
        <div
          className={`flex items-center gap-1 ${
            isPositive ? "price-up" : "price-down"
          }`}
        >
          <span className="text-lg">{isPositive ? "▲" : "▼"}</span>
          <span className="font-bold">{changePercent}%</span>
        </div>
      </div>

      <div className="mb-4">
        <p className="text-3xl font-bold font-mono">
          {currency}
          {price.toLocaleString("en-US", { minimumFractionDigits: 2 })}
        </p>
        <p className={`text-sm ${isPositive ? "price-up" : "price-down"}`}>
          {isPositive ? "+" : ""}
          {change.toFixed(2)} today
        </p>
      </div>

      <div className="flex items-center justify-between text-sm text-zinc-500 mb-4">
        <span>Volume</span>
        <span className="font-mono">{volume}</span>
      </div>

      <div className="flex gap-2">
        <button
          onClick={onMint}
          disabled={!isConnected}
          className={`flex-1 py-2.5 rounded-lg font-medium transition-all ${
            isConnected
              ? "btn-success"
              : "bg-zinc-700 text-zinc-400 cursor-not-allowed"
          }`}
        >
          {isConnected ? "Mint Synthetic" : "Connect Wallet"}
        </button>
      </div>
    </div>
  );
}
