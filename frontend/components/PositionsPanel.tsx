"use client";

// Mock positions data
const mockPositions = [
  {
    id: "1",
    symbol: "AAPL",
    syntheticAmount: "10.5",
    collateralAmount: "2.5",
    collateralType: "ETH",
    healthFactor: 1.85,
    mintedAt: "2024-12-28",
  },
  {
    id: "2",
    symbol: "PETR4",
    syntheticAmount: "500",
    collateralAmount: "1.2",
    collateralType: "ETH",
    healthFactor: 1.45,
    mintedAt: "2024-12-30",
  },
  {
    id: "3",
    symbol: "TSLA",
    syntheticAmount: "5.25",
    collateralAmount: "1.8",
    collateralType: "ETH",
    healthFactor: 2.1,
    mintedAt: "2024-12-31",
  },
];

export function PositionsPanel() {
  const getHealthBadge = (hf: number) => {
    if (hf >= 1.5) return "badge-success";
    if (hf >= 1.2) return "badge-warning";
    return "badge-danger";
  };

  return (
    <section className="mb-8">
      <div className="flex items-center justify-between mb-6">
        <h2 className="text-2xl font-bold">Your Positions</h2>
        <span className="badge badge-info">{mockPositions.length} Active</span>
      </div>

      {mockPositions.length === 0 ? (
        <div className="card text-center py-12">
          <p className="text-zinc-400 text-lg mb-4">No open positions yet</p>
          <p className="text-zinc-500">Mint synthetic stocks to get started</p>
        </div>
      ) : (
        <div className="card overflow-hidden">
          <table className="w-full">
            <thead>
              <tr className="border-b border-zinc-800 text-zinc-400 text-sm">
                <th className="text-left py-4 px-4">Asset</th>
                <th className="text-right py-4 px-4">Synthetic Amount</th>
                <th className="text-right py-4 px-4">Collateral</th>
                <th className="text-right py-4 px-4">Health Factor</th>
                <th className="text-right py-4 px-4">Actions</th>
              </tr>
            </thead>
            <tbody>
              {mockPositions.map((position) => (
                <tr key={position.id} className="table-row">
                  <td className="py-4 px-4">
                    <div className="flex items-center gap-3">
                      <div className="w-10 h-10 rounded-full bg-gradient-to-br from-indigo-500 to-purple-600 flex items-center justify-center font-bold">
                        {position.symbol.slice(0, 2)}
                      </div>
                      <div>
                        <p className="font-bold">s{position.symbol}</p>
                        <p className="text-zinc-500 text-sm">
                          {position.symbol}
                        </p>
                      </div>
                    </div>
                  </td>
                  <td className="py-4 px-4 text-right font-mono">
                    {position.syntheticAmount}
                  </td>
                  <td className="py-4 px-4 text-right">
                    <span className="font-mono">
                      {position.collateralAmount}
                    </span>
                    <span className="text-zinc-500 ml-1">
                      {position.collateralType}
                    </span>
                  </td>
                  <td className="py-4 px-4 text-right">
                    <span
                      className={`badge ${getHealthBadge(
                        position.healthFactor
                      )}`}
                    >
                      {position.healthFactor.toFixed(2)}
                    </span>
                  </td>
                  <td className="py-4 px-4 text-right">
                    <div className="flex justify-end gap-2">
                      <button className="btn-secondary text-sm px-3 py-1">
                        Add Collateral
                      </button>
                      <button className="btn-danger text-sm px-3 py-1">
                        Close
                      </button>
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {/* Summary Stats */}
      <div className="grid grid-cols-1 md:grid-cols-3 gap-4 mt-6">
        <div className="card bg-zinc-900/50">
          <p className="text-zinc-400 text-sm mb-1">Total Collateral Locked</p>
          <p className="text-2xl font-bold font-mono">5.5 ETH</p>
          <p className="text-zinc-500 text-sm">≈ $16,500</p>
        </div>
        <div className="card bg-zinc-900/50">
          <p className="text-zinc-400 text-sm mb-1">Total Synthetic Value</p>
          <p className="text-2xl font-bold font-mono">$4,238.45</p>
          <p className="text-emerald-400 text-sm">+$125.30 today</p>
        </div>
        <div className="card bg-zinc-900/50">
          <p className="text-zinc-400 text-sm mb-1">Average Health Factor</p>
          <p className="text-2xl font-bold text-emerald-400">1.80</p>
          <p className="text-zinc-500 text-sm">Healthy</p>
        </div>
      </div>
    </section>
  );
}
