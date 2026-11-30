use anchor_lang::prelude::*;
use anchor_spl::token::{transfer, Token, TokenAccount, Transfer};

declare_id!("ColVlt1111111111111111111111111111111111111");

/// Collateral Vault Program
///
/// Manages user collateral deposits and synthetic stock positions.
/// Users deposit SOL or SPL tokens as collateral to mint synthetic stocks.

#[program]
pub mod collateral_vault {
    use super::*;

    /// Initialize the vault state
    pub fn initialize(ctx: Context<Initialize>) -> Result<()> {
        let vault = &mut ctx.accounts.vault;
        vault.admin = ctx.accounts.admin.key();
        vault.synth_factory = Pubkey::default();
        vault.price_oracle = Pubkey::default();
        vault.liquidation_engine = Pubkey::default();
        vault.position_count = 0;
        vault.total_collateral_sol = 0;
        vault.total_debt = 0;
        vault.protocol_fee_bps = 30; // 0.3%
        vault.min_collateral_ratio = 15000; // 150%
        vault.liquidation_threshold = 12000; // 120%
        vault.bump = ctx.bumps.vault;
        vault.paused = false;

        emit!(VaultInitialized {
            admin: vault.admin,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Configure vault dependencies
    pub fn configure(
        ctx: Context<Configure>,
        synth_factory: Pubkey,
        price_oracle: Pubkey,
        liquidation_engine: Pubkey,
    ) -> Result<()> {
        let vault = &mut ctx.accounts.vault;
        vault.synth_factory = synth_factory;
        vault.price_oracle = price_oracle;
        vault.liquidation_engine = liquidation_engine;

        emit!(VaultConfigured {
            synth_factory,
            price_oracle,
            liquidation_engine,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Deposit SOL and create a position
    pub fn deposit_sol(ctx: Context<DepositSol>, stock_symbol: [u8; 8], amount: u64) -> Result<()> {
        require!(!ctx.accounts.vault.paused, VaultError::VaultPaused);
        require!(amount > 0, VaultError::ZeroAmount);

        let vault = &mut ctx.accounts.vault;
        let position = &mut ctx.accounts.position;

        // Transfer SOL to vault
        let cpi_context = CpiContext::new(
            ctx.accounts.system_program.to_account_info(),
            anchor_lang::system_program::Transfer {
                from: ctx.accounts.owner.to_account_info(),
                to: ctx.accounts.vault_sol_account.to_account_info(),
            },
        );
        anchor_lang::system_program::transfer(cpi_context, amount)?;

        // Initialize or update position
        if position.owner == Pubkey::default() {
            // New position
            vault.position_count += 1;
            position.id = vault.position_count;
            position.owner = ctx.accounts.owner.key();
            position.stock_symbol = stock_symbol;
            position.collateral_amount = amount;
            position.synthetic_amount = 0;
            position.created_at = Clock::get()?.unix_timestamp;
            position.last_update = Clock::get()?.unix_timestamp;
            position.is_active = true;
            position.bump = ctx.bumps.position;
        } else {
            // Add to existing position
            position.collateral_amount += amount;
            position.last_update = Clock::get()?.unix_timestamp;
        }

        vault.total_collateral_sol += amount;

        emit!(CollateralDeposited {
            position_id: position.id,
            owner: position.owner,
            amount,
            new_collateral: position.collateral_amount,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Withdraw collateral
    pub fn withdraw(ctx: Context<Withdraw>, amount: u64) -> Result<()> {
        require!(!ctx.accounts.vault.paused, VaultError::VaultPaused);

        let vault = &mut ctx.accounts.vault;
        let position = &mut ctx.accounts.position;

        require!(position.is_active, VaultError::PositionClosed);
        require!(
            position.owner == ctx.accounts.owner.key(),
            VaultError::NotOwner
        );
        require!(
            amount <= position.collateral_amount,
            VaultError::InsufficientCollateral
        );

        // Check collateral ratio after withdrawal
        if position.synthetic_amount > 0 {
            let new_collateral = position.collateral_amount - amount;
            // In production, would fetch actual prices here
            // For now, simplified check
            let ratio = calculate_collateral_ratio(
                new_collateral,
                position.synthetic_amount,
                3000_00000000,
                150_00000000,
            );
            require!(
                ratio >= vault.min_collateral_ratio,
                VaultError::CollateralRatioTooLow
            );
        }

        // Transfer SOL back to user
        **ctx
            .accounts
            .vault_sol_account
            .to_account_info()
            .try_borrow_mut_lamports()? -= amount;
        **ctx
            .accounts
            .owner
            .to_account_info()
            .try_borrow_mut_lamports()? += amount;

        position.collateral_amount -= amount;
        position.last_update = Clock::get()?.unix_timestamp;
        vault.total_collateral_sol -= amount;

        emit!(CollateralWithdrawn {
            position_id: position.id,
            owner: position.owner,
            amount,
            remaining_collateral: position.collateral_amount,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Mint synthetic tokens against collateral
    pub fn mint_synthetic(ctx: Context<MintSynthetic>, amount: u64) -> Result<()> {
        require!(!ctx.accounts.vault.paused, VaultError::VaultPaused);
        require!(amount > 0, VaultError::ZeroAmount);

        let vault = &mut ctx.accounts.vault;
        let position = &mut ctx.accounts.position;

        require!(position.is_active, VaultError::PositionClosed);
        require!(
            position.owner == ctx.accounts.owner.key(),
            VaultError::NotOwner
        );

        // Check collateral ratio after minting
        let new_debt = position.synthetic_amount + amount;
        // In production, would fetch actual prices here
        let ratio = calculate_collateral_ratio(
            position.collateral_amount,
            new_debt,
            3000_00000000,
            150_00000000,
        );
        require!(
            ratio >= vault.min_collateral_ratio,
            VaultError::CollateralRatioTooLow
        );

        // Calculate fee
        let fee = (amount * vault.protocol_fee_bps as u64) / 10000;
        let net_amount = amount - fee;

        // Update position
        position.synthetic_amount = new_debt;
        position.last_update = Clock::get()?.unix_timestamp;
        vault.total_debt += amount;

        // In production, would CPI to synth_factory to mint tokens

        emit!(SyntheticMinted {
            position_id: position.id,
            owner: position.owner,
            amount: net_amount,
            new_debt: position.synthetic_amount,
            fee,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Burn synthetic tokens to reduce debt
    pub fn burn_synthetic(ctx: Context<BurnSynthetic>, amount: u64) -> Result<()> {
        let vault = &mut ctx.accounts.vault;
        let position = &mut ctx.accounts.position;

        require!(amount > 0, VaultError::ZeroAmount);

        let burn_amount = if amount > position.synthetic_amount {
            position.synthetic_amount
        } else {
            amount
        };

        position.synthetic_amount -= burn_amount;
        position.last_update = Clock::get()?.unix_timestamp;
        vault.total_debt -= burn_amount;

        // In production, would CPI to synth_factory to burn tokens

        emit!(SyntheticBurned {
            position_id: position.id,
            owner: ctx.accounts.owner.key(),
            amount: burn_amount,
            remaining_debt: position.synthetic_amount,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Close a position (repay all debt and withdraw all collateral)
    pub fn close_position(ctx: Context<ClosePosition>) -> Result<()> {
        let vault = &mut ctx.accounts.vault;
        let position = &mut ctx.accounts.position;

        require!(position.is_active, VaultError::PositionClosed);
        require!(
            position.owner == ctx.accounts.owner.key(),
            VaultError::NotOwner
        );
        require!(position.synthetic_amount == 0, VaultError::DebtRemaining);

        // Transfer remaining collateral back to user
        let collateral = position.collateral_amount;
        **ctx
            .accounts
            .vault_sol_account
            .to_account_info()
            .try_borrow_mut_lamports()? -= collateral;
        **ctx
            .accounts
            .owner
            .to_account_info()
            .try_borrow_mut_lamports()? += collateral;

        vault.total_collateral_sol -= collateral;

        position.collateral_amount = 0;
        position.is_active = false;
        position.last_update = Clock::get()?.unix_timestamp;

        emit!(PositionClosed {
            position_id: position.id,
            owner: position.owner,
            collateral_returned: collateral,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Pause/unpause the vault (admin only)
    pub fn set_paused(ctx: Context<AdminAction>, paused: bool) -> Result<()> {
        ctx.accounts.vault.paused = paused;

        emit!(VaultPauseToggled {
            paused,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Update protocol fee
    pub fn set_protocol_fee(ctx: Context<AdminAction>, fee_bps: u16) -> Result<()> {
        require!(fee_bps <= 1000, VaultError::FeeTooHigh); // Max 10%
        ctx.accounts.vault.protocol_fee_bps = fee_bps;

        emit!(ProtocolFeeUpdated {
            new_fee_bps: fee_bps,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Update collateral ratio
    pub fn set_min_collateral_ratio(ctx: Context<AdminAction>, ratio: u16) -> Result<()> {
        require!(ratio >= 11000, VaultError::RatioTooLow); // Min 110%
        ctx.accounts.vault.min_collateral_ratio = ratio;

        emit!(CollateralRatioUpdated {
            new_ratio: ratio,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }
}

// ============ Helper Functions ============

/// Calculate collateral ratio (simplified)
fn calculate_collateral_ratio(
    collateral_amount: u64,
    debt_amount: u64,
    sol_price: u64,   // 8 decimals
    stock_price: u64, // 8 decimals
) -> u16 {
    if debt_amount == 0 {
        return u16::MAX;
    }

    // collateral_value = collateral_amount * sol_price / 1e8 (to get USD value in 1e8)
    // debt_value = debt_amount * stock_price / 1e8
    // ratio = (collateral_value * 10000) / debt_value

    let collateral_value = (collateral_amount as u128 * sol_price as u128) / 100_000_000;
    let debt_value = (debt_amount as u128 * stock_price as u128) / 100_000_000;

    if debt_value == 0 {
        return u16::MAX;
    }

    let ratio = (collateral_value * 10000) / debt_value;

    if ratio > u16::MAX as u128 {
        u16::MAX
    } else {
        ratio as u16
    }
}

// ============ Accounts ============

#[derive(Accounts)]
pub struct Initialize<'info> {
    #[account(
        init,
        payer = admin,
        space = 8 + Vault::INIT_SPACE,
        seeds = [b"vault"],
        bump,
    )]
    pub vault: Account<'info, Vault>,

    #[account(mut)]
    pub admin: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Configure<'info> {
    #[account(
        mut,
        seeds = [b"vault"],
        bump = vault.bump,
        has_one = admin @ VaultError::Unauthorized,
    )]
    pub vault: Account<'info, Vault>,

    pub admin: Signer<'info>,
}

#[derive(Accounts)]
#[instruction(stock_symbol: [u8; 8])]
pub struct DepositSol<'info> {
    #[account(
        mut,
        seeds = [b"vault"],
        bump = vault.bump,
    )]
    pub vault: Account<'info, Vault>,

    /// CHECK: This is the vault's SOL account
    #[account(
        mut,
        seeds = [b"vault_sol"],
        bump,
    )]
    pub vault_sol_account: UncheckedAccount<'info>,

    #[account(
        init_if_needed,
        payer = owner,
        space = 8 + Position::INIT_SPACE,
        seeds = [b"position", owner.key().as_ref(), &stock_symbol],
        bump,
    )]
    pub position: Account<'info, Position>,

    #[account(mut)]
    pub owner: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Withdraw<'info> {
    #[account(
        mut,
        seeds = [b"vault"],
        bump = vault.bump,
    )]
    pub vault: Account<'info, Vault>,

    /// CHECK: This is the vault's SOL account
    #[account(
        mut,
        seeds = [b"vault_sol"],
        bump,
    )]
    pub vault_sol_account: UncheckedAccount<'info>,

    #[account(
        mut,
        seeds = [b"position", owner.key().as_ref(), &position.stock_symbol],
        bump = position.bump,
    )]
    pub position: Account<'info, Position>,

    #[account(mut)]
    pub owner: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct MintSynthetic<'info> {
    #[account(
        mut,
        seeds = [b"vault"],
        bump = vault.bump,
    )]
    pub vault: Account<'info, Vault>,

    #[account(
        mut,
        seeds = [b"position", owner.key().as_ref(), &position.stock_symbol],
        bump = position.bump,
    )]
    pub position: Account<'info, Position>,

    #[account(mut)]
    pub owner: Signer<'info>,
}

#[derive(Accounts)]
pub struct BurnSynthetic<'info> {
    #[account(
        mut,
        seeds = [b"vault"],
        bump = vault.bump,
    )]
    pub vault: Account<'info, Vault>,

    #[account(
        mut,
        seeds = [b"position", owner.key().as_ref(), &position.stock_symbol],
        bump = position.bump,
    )]
    pub position: Account<'info, Position>,

    #[account(mut)]
    pub owner: Signer<'info>,
}

#[derive(Accounts)]
pub struct ClosePosition<'info> {
    #[account(
        mut,
        seeds = [b"vault"],
        bump = vault.bump,
    )]
    pub vault: Account<'info, Vault>,

    /// CHECK: Vault SOL account
    #[account(
        mut,
        seeds = [b"vault_sol"],
        bump,
    )]
    pub vault_sol_account: UncheckedAccount<'info>,

    #[account(
        mut,
        seeds = [b"position", owner.key().as_ref(), &position.stock_symbol],
        bump = position.bump,
    )]
    pub position: Account<'info, Position>,

    #[account(mut)]
    pub owner: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct AdminAction<'info> {
    #[account(
        mut,
        seeds = [b"vault"],
        bump = vault.bump,
        has_one = admin @ VaultError::Unauthorized,
    )]
    pub vault: Account<'info, Vault>,

    pub admin: Signer<'info>,
}

// ============ State ============

#[account]
#[derive(InitSpace)]
pub struct Vault {
    /// Admin authority
    pub admin: Pubkey,
    /// Synth factory program
    pub synth_factory: Pubkey,
    /// Price oracle program
    pub price_oracle: Pubkey,
    /// Liquidation engine program
    pub liquidation_engine: Pubkey,
    /// Total positions created
    pub position_count: u64,
    /// Total SOL collateral
    pub total_collateral_sol: u64,
    /// Total synthetic debt
    pub total_debt: u64,
    /// Protocol fee in basis points
    pub protocol_fee_bps: u16,
    /// Minimum collateral ratio (basis points)
    pub min_collateral_ratio: u16,
    /// Liquidation threshold (basis points)
    pub liquidation_threshold: u16,
    /// PDA bump
    pub bump: u8,
    /// Whether vault is paused
    pub paused: bool,
}

#[account]
#[derive(InitSpace)]
pub struct Position {
    /// Position ID
    pub id: u64,
    /// Position owner
    pub owner: Pubkey,
    /// Stock symbol
    pub stock_symbol: [u8; 8],
    /// Collateral amount (lamports for SOL)
    pub collateral_amount: u64,
    /// Synthetic tokens minted
    pub synthetic_amount: u64,
    /// Creation timestamp
    pub created_at: i64,
    /// Last update timestamp
    pub last_update: i64,
    /// Whether position is active
    pub is_active: bool,
    /// PDA bump
    pub bump: u8,
}

// ============ Events ============

#[event]
pub struct VaultInitialized {
    pub admin: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct VaultConfigured {
    pub synth_factory: Pubkey,
    pub price_oracle: Pubkey,
    pub liquidation_engine: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct CollateralDeposited {
    pub position_id: u64,
    pub owner: Pubkey,
    pub amount: u64,
    pub new_collateral: u64,
    pub timestamp: i64,
}

#[event]
pub struct CollateralWithdrawn {
    pub position_id: u64,
    pub owner: Pubkey,
    pub amount: u64,
    pub remaining_collateral: u64,
    pub timestamp: i64,
}

#[event]
pub struct SyntheticMinted {
    pub position_id: u64,
    pub owner: Pubkey,
    pub amount: u64,
    pub new_debt: u64,
    pub fee: u64,
    pub timestamp: i64,
}

#[event]
pub struct SyntheticBurned {
    pub position_id: u64,
    pub owner: Pubkey,
    pub amount: u64,
    pub remaining_debt: u64,
    pub timestamp: i64,
}

#[event]
pub struct PositionClosed {
    pub position_id: u64,
    pub owner: Pubkey,
    pub collateral_returned: u64,
    pub timestamp: i64,
}

#[event]
pub struct VaultPauseToggled {
    pub paused: bool,
    pub timestamp: i64,
}

#[event]
pub struct ProtocolFeeUpdated {
    pub new_fee_bps: u16,
    pub timestamp: i64,
}

#[event]
pub struct CollateralRatioUpdated {
    pub new_ratio: u16,
    pub timestamp: i64,
}

// ============ Errors ============

#[error_code]
pub enum VaultError {
    #[msg("Unauthorized access")]
    Unauthorized,
    #[msg("Vault is paused")]
    VaultPaused,
    #[msg("Zero amount")]
    ZeroAmount,
    #[msg("Position is closed")]
    PositionClosed,
    #[msg("Not position owner")]
    NotOwner,
    #[msg("Insufficient collateral")]
    InsufficientCollateral,
    #[msg("Collateral ratio too low")]
    CollateralRatioTooLow,
    #[msg("Debt remaining")]
    DebtRemaining,
    #[msg("Fee too high")]
    FeeTooHigh,
    #[msg("Ratio too low")]
    RatioTooLow,
}
