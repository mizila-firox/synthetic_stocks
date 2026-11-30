use anchor_lang::prelude::*;
use pyth_solana_receiver_sdk::price_update::PriceUpdateV2;

declare_id!("PrcOrc1111111111111111111111111111111111111");

/// Price Oracle Program
///
/// Integrates with Pyth Network for price feeds and provides
/// fallback mechanisms for stocks without Pyth coverage.
/// Also supports keeper-updated prices for off-chain data.

#[program]
pub mod price_oracle {
    use super::*;

    /// Initialize the oracle state
    pub fn initialize(ctx: Context<Initialize>) -> Result<()> {
        let oracle = &mut ctx.accounts.oracle;
        oracle.admin = ctx.accounts.admin.key();
        oracle.keeper = ctx.accounts.admin.key();
        oracle.price_count = 0;
        oracle.max_staleness = 3600; // 1 hour default
        oracle.bump = ctx.bumps.oracle;

        emit!(OracleInitialized {
            admin: oracle.admin,
            max_staleness: oracle.max_staleness,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Register a price feed
    pub fn register_price_feed(
        ctx: Context<RegisterPriceFeed>,
        symbol: [u8; 8],
        pyth_price_id: Pubkey,
        use_pyth: bool,
    ) -> Result<()> {
        let oracle = &mut ctx.accounts.oracle;
        let price_feed = &mut ctx.accounts.price_feed;

        price_feed.symbol = symbol;
        price_feed.pyth_price_id = pyth_price_id;
        price_feed.use_pyth = use_pyth;
        price_feed.price = 0;
        price_feed.confidence = 0;
        price_feed.last_update = 0;
        price_feed.bump = ctx.bumps.price_feed;

        oracle.price_count += 1;

        emit!(PriceFeedRegistered {
            symbol,
            pyth_price_id,
            use_pyth,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Update price from Pyth
    pub fn update_price_from_pyth(ctx: Context<UpdatePriceFromPyth>) -> Result<()> {
        let price_feed = &mut ctx.accounts.price_feed;
        let pyth_price_update = &ctx.accounts.pyth_price_update;

        require!(price_feed.use_pyth, OracleError::PythNotEnabled);

        // Get price from Pyth
        let price_data = pyth_price_update.get_price_no_older_than(
            &Clock::get()?,
            ctx.accounts.oracle.max_staleness as u64,
            &price_feed.pyth_price_id,
        )?;

        // Update our price feed
        price_feed.price = price_data.price as u64;
        price_feed.confidence = price_data.conf as u64;
        price_feed.last_update = Clock::get()?.unix_timestamp;
        price_feed.expo = price_data.exponent as i8;

        emit!(PriceUpdated {
            symbol: price_feed.symbol,
            price: price_feed.price,
            confidence: price_feed.confidence,
            source: PriceSource::Pyth,
            timestamp: price_feed.last_update,
        });

        Ok(())
    }

    /// Update price from keeper (for stocks without Pyth)
    pub fn update_price_from_keeper(
        ctx: Context<UpdatePriceFromKeeper>,
        price: u64,
        confidence: u64,
    ) -> Result<()> {
        let price_feed = &mut ctx.accounts.price_feed;

        require!(price > 0, OracleError::InvalidPrice);

        // Check for large deviation
        if price_feed.price > 0 {
            let old = price_feed.price;
            let diff = if price > old {
                price - old
            } else {
                old - price
            };
            let deviation = (diff * 10000) / old;

            if deviation > 1000 {
                // >10% deviation
                emit!(PriceDeviationAlert {
                    symbol: price_feed.symbol,
                    old_price: old,
                    new_price: price,
                    deviation_bps: deviation as u16,
                    timestamp: Clock::get()?.unix_timestamp,
                });
            }
        }

        price_feed.price = price;
        price_feed.confidence = confidence;
        price_feed.last_update = Clock::get()?.unix_timestamp;

        emit!(PriceUpdated {
            symbol: price_feed.symbol,
            price: price_feed.price,
            confidence: price_feed.confidence,
            source: PriceSource::Keeper,
            timestamp: price_feed.last_update,
        });

        Ok(())
    }

    /// Batch update prices from keeper
    pub fn batch_update_prices(
        ctx: Context<BatchUpdatePrices>,
        prices: Vec<PriceUpdate>,
    ) -> Result<()> {
        require!(prices.len() <= 20, OracleError::TooManyUpdates);

        let timestamp = Clock::get()?.unix_timestamp;

        // Note: In a real implementation, would need to pass multiple accounts
        // This is a simplified version

        emit!(BatchPriceUpdated {
            count: prices.len() as u16,
            keeper: ctx.accounts.keeper.key(),
            timestamp,
        });

        Ok(())
    }

    /// Set max staleness
    pub fn set_max_staleness(ctx: Context<AdminAction>, max_staleness: i64) -> Result<()> {
        require!(max_staleness >= 60, OracleError::StalenessToShort); // Min 1 minute
        require!(max_staleness <= 86400, OracleError::StalenessToLong); // Max 1 day

        ctx.accounts.oracle.max_staleness = max_staleness;

        emit!(MaxStalenessUpdated {
            max_staleness,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Set keeper
    pub fn set_keeper(ctx: Context<AdminAction>, keeper: Pubkey) -> Result<()> {
        ctx.accounts.oracle.keeper = keeper;

        emit!(KeeperUpdated {
            keeper,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Transfer admin
    pub fn transfer_admin(ctx: Context<AdminAction>, new_admin: Pubkey) -> Result<()> {
        let old_admin = ctx.accounts.oracle.admin;
        ctx.accounts.oracle.admin = new_admin;

        emit!(AdminTransferred {
            old_admin,
            new_admin,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }
}

// ============ Helper Types ============

#[derive(AnchorSerialize, AnchorDeserialize, Clone)]
pub struct PriceUpdate {
    pub symbol: [u8; 8],
    pub price: u64,
    pub confidence: u64,
}

#[derive(AnchorSerialize, AnchorDeserialize, Clone)]
pub enum PriceSource {
    Pyth,
    Keeper,
    Fallback,
}

// ============ Accounts ============

#[derive(Accounts)]
pub struct Initialize<'info> {
    #[account(
        init,
        payer = admin,
        space = 8 + Oracle::INIT_SPACE,
        seeds = [b"oracle"],
        bump,
    )]
    pub oracle: Account<'info, Oracle>,

    #[account(mut)]
    pub admin: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
#[instruction(symbol: [u8; 8])]
pub struct RegisterPriceFeed<'info> {
    #[account(
        mut,
        seeds = [b"oracle"],
        bump = oracle.bump,
        has_one = admin @ OracleError::Unauthorized,
    )]
    pub oracle: Account<'info, Oracle>,

    #[account(
        init,
        payer = admin,
        space = 8 + PriceFeed::INIT_SPACE,
        seeds = [b"price_feed", &symbol],
        bump,
    )]
    pub price_feed: Account<'info, PriceFeed>,

    #[account(mut)]
    pub admin: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct UpdatePriceFromPyth<'info> {
    #[account(
        seeds = [b"oracle"],
        bump = oracle.bump,
    )]
    pub oracle: Account<'info, Oracle>,

    #[account(
        mut,
        seeds = [b"price_feed", &price_feed.symbol],
        bump = price_feed.bump,
    )]
    pub price_feed: Account<'info, PriceFeed>,

    /// Pyth price update account
    pub pyth_price_update: Account<'info, PriceUpdateV2>,
}

#[derive(Accounts)]
pub struct UpdatePriceFromKeeper<'info> {
    #[account(
        seeds = [b"oracle"],
        bump = oracle.bump,
        has_one = keeper @ OracleError::Unauthorized,
    )]
    pub oracle: Account<'info, Oracle>,

    #[account(
        mut,
        seeds = [b"price_feed", &price_feed.symbol],
        bump = price_feed.bump,
    )]
    pub price_feed: Account<'info, PriceFeed>,

    pub keeper: Signer<'info>,
}

#[derive(Accounts)]
pub struct BatchUpdatePrices<'info> {
    #[account(
        seeds = [b"oracle"],
        bump = oracle.bump,
        has_one = keeper @ OracleError::Unauthorized,
    )]
    pub oracle: Account<'info, Oracle>,

    pub keeper: Signer<'info>,
}

#[derive(Accounts)]
pub struct AdminAction<'info> {
    #[account(
        mut,
        seeds = [b"oracle"],
        bump = oracle.bump,
        has_one = admin @ OracleError::Unauthorized,
    )]
    pub oracle: Account<'info, Oracle>,

    pub admin: Signer<'info>,
}

// ============ State ============

#[account]
#[derive(InitSpace)]
pub struct Oracle {
    /// Admin authority
    pub admin: Pubkey,
    /// Authorized keeper for price updates
    pub keeper: Pubkey,
    /// Total price feeds registered
    pub price_count: u32,
    /// Maximum allowed staleness (seconds)
    pub max_staleness: i64,
    /// PDA bump
    pub bump: u8,
}

#[account]
#[derive(InitSpace)]
pub struct PriceFeed {
    /// Stock symbol
    pub symbol: [u8; 8],
    /// Pyth price feed ID
    pub pyth_price_id: Pubkey,
    /// Whether to use Pyth for this feed
    pub use_pyth: bool,
    /// Current price (in USD with decimals)
    pub price: u64,
    /// Price confidence interval
    pub confidence: u64,
    /// Price exponent
    pub expo: i8,
    /// Last update timestamp
    pub last_update: i64,
    /// PDA bump
    pub bump: u8,
}

// ============ Events ============

#[event]
pub struct OracleInitialized {
    pub admin: Pubkey,
    pub max_staleness: i64,
    pub timestamp: i64,
}

#[event]
pub struct PriceFeedRegistered {
    pub symbol: [u8; 8],
    pub pyth_price_id: Pubkey,
    pub use_pyth: bool,
    pub timestamp: i64,
}

#[event]
pub struct PriceUpdated {
    pub symbol: [u8; 8],
    pub price: u64,
    pub confidence: u64,
    pub source: PriceSource,
    pub timestamp: i64,
}

#[event]
pub struct PriceDeviationAlert {
    pub symbol: [u8; 8],
    pub old_price: u64,
    pub new_price: u64,
    pub deviation_bps: u16,
    pub timestamp: i64,
}

#[event]
pub struct BatchPriceUpdated {
    pub count: u16,
    pub keeper: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct MaxStalenessUpdated {
    pub max_staleness: i64,
    pub timestamp: i64,
}

#[event]
pub struct KeeperUpdated {
    pub keeper: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct AdminTransferred {
    pub old_admin: Pubkey,
    pub new_admin: Pubkey,
    pub timestamp: i64,
}

// ============ Errors ============

#[error_code]
pub enum OracleError {
    #[msg("Unauthorized access")]
    Unauthorized,
    #[msg("Pyth not enabled for this feed")]
    PythNotEnabled,
    #[msg("Invalid price")]
    InvalidPrice,
    #[msg("Price is stale")]
    StalePrice,
    #[msg("Too many updates in batch")]
    TooManyUpdates,
    #[msg("Staleness too short")]
    StalenessToShort,
    #[msg("Staleness too long")]
    StalenessToLong,
    #[msg("Price feed not found")]
    PriceFeedNotFound,
}
