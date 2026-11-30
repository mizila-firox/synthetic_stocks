use anchor_lang::prelude::*;

declare_id!("StkReg1111111111111111111111111111111111111");

/// Stock Registry Program for Solana
/// 
/// Manages the registration and metadata of stocks that can be synthesized
/// on the protocol. Stores stock information, oracle configurations,
/// and links to synthetic SPL tokens.

#[program]
pub mod stock_registry {
    use super::*;

    /// Initialize the global registry state
    pub fn initialize(ctx: Context<Initialize>) -> Result<()> {
        let registry = &mut ctx.accounts.registry;
        registry.admin = ctx.accounts.admin.key();
        registry.stock_count = 0;
        registry.active_stock_count = 0;
        registry.bump = ctx.bumps.registry;
        
        emit!(RegistryInitialized {
            admin: registry.admin,
            timestamp: Clock::get()?.unix_timestamp,
        });
        
        Ok(())
    }

    /// Register a new stock
    pub fn register_stock(
        ctx: Context<RegisterStock>,
        symbol: [u8; 8],
        name: [u8; 32],
        exchange: u8,
        pyth_price_id: Pubkey,
        decimals: u8,
    ) -> Result<()> {
        let registry = &mut ctx.accounts.registry;
        let stock = &mut ctx.accounts.stock;
        
        // Validate exchange
        require!(exchange <= 2, StockRegistryError::InvalidExchange);
        
        stock.symbol = symbol;
        stock.name = name;
        stock.exchange = exchange;
        stock.pyth_price_id = pyth_price_id;
        stock.synthetic_mint = Pubkey::default();
        stock.decimals = decimals;
        stock.is_active = false;
        stock.min_collateral_ratio = 15000; // 150%
        stock.bump = ctx.bumps.stock;
        stock.created_at = Clock::get()?.unix_timestamp;
        
        registry.stock_count += 1;
        
        emit!(StockRegistered {
            symbol,
            name,
            exchange,
            timestamp: Clock::get()?.unix_timestamp,
        });
        
        Ok(())
    }

    /// Update stock oracle configuration
    pub fn update_oracle(
        ctx: Context<UpdateStock>,
        pyth_price_id: Pubkey,
    ) -> Result<()> {
        let stock = &mut ctx.accounts.stock;
        stock.pyth_price_id = pyth_price_id;
        
        emit!(StockOracleUpdated {
            symbol: stock.symbol,
            pyth_price_id,
            timestamp: Clock::get()?.unix_timestamp,
        });
        
        Ok(())
    }

    /// Set synthetic token mint for a stock
    pub fn set_synthetic_mint(
        ctx: Context<UpdateStock>,
        synthetic_mint: Pubkey,
    ) -> Result<()> {
        let stock = &mut ctx.accounts.stock;
        stock.synthetic_mint = synthetic_mint;
        
        emit!(SyntheticMintSet {
            symbol: stock.symbol,
            synthetic_mint,
            timestamp: Clock::get()?.unix_timestamp,
        });
        
        Ok(())
    }

    /// Activate a stock for trading
    pub fn activate_stock(ctx: Context<UpdateStock>) -> Result<()> {
        let registry = &mut ctx.accounts.registry;
        let stock = &mut ctx.accounts.stock;
        
        require!(!stock.is_active, StockRegistryError::AlreadyActive);
        
        stock.is_active = true;
        registry.active_stock_count += 1;
        
        emit!(StockActivated {
            symbol: stock.symbol,
            timestamp: Clock::get()?.unix_timestamp,
        });
        
        Ok(())
    }

    /// Deactivate a stock (halt trading)
    pub fn deactivate_stock(ctx: Context<UpdateStock>) -> Result<()> {
        let registry = &mut ctx.accounts.registry;
        let stock = &mut ctx.accounts.stock;
        
        require!(stock.is_active, StockRegistryError::NotActive);
        
        stock.is_active = false;
        registry.active_stock_count -= 1;
        
        emit!(StockDeactivated {
            symbol: stock.symbol,
            timestamp: Clock::get()?.unix_timestamp,
        });
        
        Ok(())
    }

    /// Update minimum collateral ratio
    pub fn set_min_collateral_ratio(
        ctx: Context<UpdateStock>,
        ratio: u16,
    ) -> Result<()> {
        require!(ratio >= 11000, StockRegistryError::CollateralRatioTooLow);
        
        let stock = &mut ctx.accounts.stock;
        stock.min_collateral_ratio = ratio;
        
        emit!(CollateralRatioUpdated {
            symbol: stock.symbol,
            ratio,
            timestamp: Clock::get()?.unix_timestamp,
        });
        
        Ok(())
    }

    /// Transfer admin role
    pub fn transfer_admin(ctx: Context<TransferAdmin>, new_admin: Pubkey) -> Result<()> {
        let registry = &mut ctx.accounts.registry;
        let old_admin = registry.admin;
        registry.admin = new_admin;
        
        emit!(AdminTransferred {
            old_admin,
            new_admin,
            timestamp: Clock::get()?.unix_timestamp,
        });
        
        Ok(())
    }
}

// ============ Accounts ============

#[derive(Accounts)]
pub struct Initialize<'info> {
    #[account(
        init,
        payer = admin,
        space = 8 + Registry::INIT_SPACE,
        seeds = [b"registry"],
        bump,
    )]
    pub registry: Account<'info, Registry>,
    
    #[account(mut)]
    pub admin: Signer<'info>,
    
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
#[instruction(symbol: [u8; 8])]
pub struct RegisterStock<'info> {
    #[account(
        mut,
        seeds = [b"registry"],
        bump = registry.bump,
        has_one = admin @ StockRegistryError::Unauthorized,
    )]
    pub registry: Account<'info, Registry>,
    
    #[account(
        init,
        payer = admin,
        space = 8 + StockInfo::INIT_SPACE,
        seeds = [b"stock", &symbol],
        bump,
    )]
    pub stock: Account<'info, StockInfo>,
    
    #[account(mut)]
    pub admin: Signer<'info>,
    
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct UpdateStock<'info> {
    #[account(
        mut,
        seeds = [b"registry"],
        bump = registry.bump,
        has_one = admin @ StockRegistryError::Unauthorized,
    )]
    pub registry: Account<'info, Registry>,
    
    #[account(
        mut,
        seeds = [b"stock", &stock.symbol],
        bump = stock.bump,
    )]
    pub stock: Account<'info, StockInfo>,
    
    pub admin: Signer<'info>,
}

#[derive(Accounts)]
pub struct TransferAdmin<'info> {
    #[account(
        mut,
        seeds = [b"registry"],
        bump = registry.bump,
        has_one = admin @ StockRegistryError::Unauthorized,
    )]
    pub registry: Account<'info, Registry>,
    
    pub admin: Signer<'info>,
}

// ============ State ============

#[account]
#[derive(InitSpace)]
pub struct Registry {
    /// Admin authority
    pub admin: Pubkey,
    /// Total number of registered stocks
    pub stock_count: u32,
    /// Number of active stocks
    pub active_stock_count: u32,
    /// PDA bump
    pub bump: u8,
}

#[account]
#[derive(InitSpace)]
pub struct StockInfo {
    /// Stock ticker symbol (e.g., "AAPL")
    #[max_len(8)]
    pub symbol: [u8; 8],
    /// Full company name
    #[max_len(32)]
    pub name: [u8; 32],
    /// Exchange code: 0=NYSE, 1=NASDAQ, 2=B3
    pub exchange: u8,
    /// Pyth price feed ID
    pub pyth_price_id: Pubkey,
    /// Synthetic SPL token mint
    pub synthetic_mint: Pubkey,
    /// Price decimals
    pub decimals: u8,
    /// Whether trading is enabled
    pub is_active: bool,
    /// Minimum collateral ratio (basis points, 15000 = 150%)
    pub min_collateral_ratio: u16,
    /// PDA bump
    pub bump: u8,
    /// Creation timestamp
    pub created_at: i64,
}

// ============ Events ============

#[event]
pub struct RegistryInitialized {
    pub admin: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct StockRegistered {
    pub symbol: [u8; 8],
    pub name: [u8; 32],
    pub exchange: u8,
    pub timestamp: i64,
}

#[event]
pub struct StockOracleUpdated {
    pub symbol: [u8; 8],
    pub pyth_price_id: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct SyntheticMintSet {
    pub symbol: [u8; 8],
    pub synthetic_mint: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct StockActivated {
    pub symbol: [u8; 8],
    pub timestamp: i64,
}

#[event]
pub struct StockDeactivated {
    pub symbol: [u8; 8],
    pub timestamp: i64,
}

#[event]
pub struct CollateralRatioUpdated {
    pub symbol: [u8; 8],
    pub ratio: u16,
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
pub enum StockRegistryError {
    #[msg("Unauthorized access")]
    Unauthorized,
    #[msg("Invalid exchange code")]
    InvalidExchange,
    #[msg("Stock already active")]
    AlreadyActive,
    #[msg("Stock not active")]
    NotActive,
    #[msg("Collateral ratio too low (minimum 110%)")]
    CollateralRatioTooLow,
    #[msg("Stock not found")]
    StockNotFound,
    #[msg("Symbol already exists")]
    SymbolExists,
}
