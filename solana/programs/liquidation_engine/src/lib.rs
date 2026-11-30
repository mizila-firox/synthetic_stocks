use anchor_lang::prelude::*;

declare_id!("LiqEng1111111111111111111111111111111111111");

/// Liquidation Engine Program
///
/// Monitors and liquidates undercollateralized positions.
/// Provides incentives for liquidators and handles bad debt.

#[program]
pub mod liquidation_engine {
    use super::*;

    /// Initialize the liquidation engine
    pub fn initialize(ctx: Context<Initialize>) -> Result<()> {
        let engine = &mut ctx.accounts.engine;
        engine.admin = ctx.accounts.admin.key();
        engine.collateral_vault = Pubkey::default();
        engine.price_oracle = Pubkey::default();
        engine.liquidation_bonus_bps = 500; // 5%
        engine.close_factor_bps = 5000; // 50%
        engine.total_liquidations = 0;
        engine.total_liquidated_value = 0;
        engine.bump = ctx.bumps.engine;
        engine.paused = false;

        emit!(EngineInitialized {
            admin: engine.admin,
            liquidation_bonus_bps: engine.liquidation_bonus_bps,
            close_factor_bps: engine.close_factor_bps,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Configure the engine dependencies
    pub fn configure(
        ctx: Context<Configure>,
        collateral_vault: Pubkey,
        price_oracle: Pubkey,
    ) -> Result<()> {
        let engine = &mut ctx.accounts.engine;
        engine.collateral_vault = collateral_vault;
        engine.price_oracle = price_oracle;

        emit!(EngineConfigured {
            collateral_vault,
            price_oracle,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Liquidate an undercollateralized position
    pub fn liquidate(ctx: Context<Liquidate>, debt_to_repay: u64) -> Result<()> {
        require!(!ctx.accounts.engine.paused, LiquidationError::EnginePaused);

        let engine = &mut ctx.accounts.engine;
        let position = &ctx.accounts.position;

        // Verify position is liquidatable
        // In production, would check health factor from price oracle
        require!(
            position.is_liquidatable(),
            LiquidationError::NotLiquidatable
        );

        // Calculate max liquidatable (close factor)
        let max_liquidatable = (position.synthetic_amount * engine.close_factor_bps as u64) / 10000;
        let actual_debt = if debt_to_repay > max_liquidatable {
            max_liquidatable
        } else {
            debt_to_repay
        };

        // Calculate collateral to receive (including bonus)
        let collateral_value =
            calculate_collateral_for_debt(actual_debt, engine.liquidation_bonus_bps);

        // Record liquidation
        let liquidation = &mut ctx.accounts.liquidation_record;
        liquidation.position_id = position.id;
        liquidation.liquidator = ctx.accounts.liquidator.key();
        liquidation.debt_repaid = actual_debt;
        liquidation.collateral_received = collateral_value;
        liquidation.bonus = (collateral_value * engine.liquidation_bonus_bps as u64) / 10000;
        liquidation.timestamp = Clock::get()?.unix_timestamp;
        liquidation.bump = ctx.bumps.liquidation_record;

        // Update engine stats
        engine.total_liquidations += 1;
        engine.total_liquidated_value += collateral_value;

        emit!(PositionLiquidated {
            position_id: position.id,
            liquidator: ctx.accounts.liquidator.key(),
            debt_repaid: actual_debt,
            collateral_received: collateral_value,
            bonus: liquidation.bonus,
            timestamp: liquidation.timestamp,
        });

        Ok(())
    }

    /// Partial liquidation
    pub fn partial_liquidate(ctx: Context<PartialLiquidate>, debt_amount: u64) -> Result<()> {
        require!(!ctx.accounts.engine.paused, LiquidationError::EnginePaused);
        require!(debt_amount > 0, LiquidationError::ZeroAmount);

        let engine = &mut ctx.accounts.engine;
        let position = &ctx.accounts.position;

        // Verify position is liquidatable
        require!(
            position.is_liquidatable(),
            LiquidationError::NotLiquidatable
        );

        // Calculate max based on close factor
        let max_liquidatable = (position.synthetic_amount * engine.close_factor_bps as u64) / 10000;
        require!(
            debt_amount <= max_liquidatable,
            LiquidationError::ExceedsCloseFactor
        );

        // Calculate collateral to receive
        let collateral_value =
            calculate_collateral_for_debt(debt_amount, engine.liquidation_bonus_bps);

        // Update stats
        engine.total_liquidations += 1;
        engine.total_liquidated_value += collateral_value;

        emit!(PartialLiquidation {
            position_id: position.id,
            liquidator: ctx.accounts.liquidator.key(),
            debt_repaid: debt_amount,
            remaining_debt: position.synthetic_amount - debt_amount,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Set liquidation bonus
    pub fn set_liquidation_bonus(ctx: Context<AdminAction>, bonus_bps: u16) -> Result<()> {
        require!(bonus_bps <= 2000, LiquidationError::BonusTooHigh); // Max 20%

        ctx.accounts.engine.liquidation_bonus_bps = bonus_bps;

        emit!(LiquidationBonusUpdated {
            bonus_bps,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Set close factor
    pub fn set_close_factor(ctx: Context<AdminAction>, close_factor_bps: u16) -> Result<()> {
        require!(
            close_factor_bps <= 10000,
            LiquidationError::InvalidCloseFactor
        );

        ctx.accounts.engine.close_factor_bps = close_factor_bps;

        emit!(CloseFactorUpdated {
            close_factor_bps,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Pause/unpause the engine
    pub fn set_paused(ctx: Context<AdminAction>, paused: bool) -> Result<()> {
        ctx.accounts.engine.paused = paused;

        emit!(EnginePauseToggled {
            paused,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Transfer admin
    pub fn transfer_admin(ctx: Context<AdminAction>, new_admin: Pubkey) -> Result<()> {
        let old_admin = ctx.accounts.engine.admin;
        ctx.accounts.engine.admin = new_admin;

        emit!(AdminTransferred {
            old_admin,
            new_admin,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }
}

// ============ Helper Functions ============

fn calculate_collateral_for_debt(debt: u64, bonus_bps: u16) -> u64 {
    // Simplified calculation
    // In production, would use actual price data
    // collateral = debt * (1 + bonus) / collateral_price * debt_price
    let with_bonus = (debt * (10000 + bonus_bps as u64)) / 10000;
    with_bonus
}

// ============ Accounts ============

#[derive(Accounts)]
pub struct Initialize<'info> {
    #[account(
        init,
        payer = admin,
        space = 8 + LiquidationEngine::INIT_SPACE,
        seeds = [b"engine"],
        bump,
    )]
    pub engine: Account<'info, LiquidationEngine>,

    #[account(mut)]
    pub admin: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Configure<'info> {
    #[account(
        mut,
        seeds = [b"engine"],
        bump = engine.bump,
        has_one = admin @ LiquidationError::Unauthorized,
    )]
    pub engine: Account<'info, LiquidationEngine>,

    pub admin: Signer<'info>,
}

#[derive(Accounts)]
pub struct Liquidate<'info> {
    #[account(
        mut,
        seeds = [b"engine"],
        bump = engine.bump,
    )]
    pub engine: Account<'info, LiquidationEngine>,

    /// The position being liquidated
    pub position: Account<'info, Position>,

    #[account(
        init,
        payer = liquidator,
        space = 8 + LiquidationRecord::INIT_SPACE,
        seeds = [b"liquidation", position.key().as_ref(), &engine.total_liquidations.to_le_bytes()],
        bump,
    )]
    pub liquidation_record: Account<'info, LiquidationRecord>,

    #[account(mut)]
    pub liquidator: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct PartialLiquidate<'info> {
    #[account(
        mut,
        seeds = [b"engine"],
        bump = engine.bump,
    )]
    pub engine: Account<'info, LiquidationEngine>,

    /// The position being liquidated
    pub position: Account<'info, Position>,

    #[account(mut)]
    pub liquidator: Signer<'info>,
}

#[derive(Accounts)]
pub struct AdminAction<'info> {
    #[account(
        mut,
        seeds = [b"engine"],
        bump = engine.bump,
        has_one = admin @ LiquidationError::Unauthorized,
    )]
    pub engine: Account<'info, LiquidationEngine>,

    pub admin: Signer<'info>,
}

// ============ State ============

#[account]
#[derive(InitSpace)]
pub struct LiquidationEngine {
    /// Admin authority
    pub admin: Pubkey,
    /// Collateral vault program
    pub collateral_vault: Pubkey,
    /// Price oracle program
    pub price_oracle: Pubkey,
    /// Liquidation bonus in basis points
    pub liquidation_bonus_bps: u16,
    /// Close factor (max % of debt liquidatable at once)
    pub close_factor_bps: u16,
    /// Total liquidations performed
    pub total_liquidations: u64,
    /// Total value liquidated
    pub total_liquidated_value: u64,
    /// PDA bump
    pub bump: u8,
    /// Whether engine is paused
    pub paused: bool,
}

/// Position struct (imported from collateral_vault in real implementation)
#[account]
#[derive(InitSpace)]
pub struct Position {
    pub id: u64,
    pub owner: Pubkey,
    pub stock_symbol: [u8; 8],
    pub collateral_amount: u64,
    pub synthetic_amount: u64,
    pub created_at: i64,
    pub last_update: i64,
    pub is_active: bool,
    pub bump: u8,
}

impl Position {
    /// Check if position is liquidatable (simplified)
    pub fn is_liquidatable(&self) -> bool {
        if !self.is_active || self.synthetic_amount == 0 {
            return false;
        }

        // Simplified check - in production would use actual prices
        // Health factor = (collateral_value * liquidation_threshold) / debt_value
        // Here we just check a ratio of 1.2 (120%)
        let ratio = (self.collateral_amount * 10000) / self.synthetic_amount;
        ratio < 12000 // Less than 120%
    }
}

#[account]
#[derive(InitSpace)]
pub struct LiquidationRecord {
    /// Position ID that was liquidated
    pub position_id: u64,
    /// Liquidator address
    pub liquidator: Pubkey,
    /// Amount of debt repaid
    pub debt_repaid: u64,
    /// Amount of collateral received
    pub collateral_received: u64,
    /// Bonus received
    pub bonus: u64,
    /// Timestamp
    pub timestamp: i64,
    /// PDA bump
    pub bump: u8,
}

// ============ Events ============

#[event]
pub struct EngineInitialized {
    pub admin: Pubkey,
    pub liquidation_bonus_bps: u16,
    pub close_factor_bps: u16,
    pub timestamp: i64,
}

#[event]
pub struct EngineConfigured {
    pub collateral_vault: Pubkey,
    pub price_oracle: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct PositionLiquidated {
    pub position_id: u64,
    pub liquidator: Pubkey,
    pub debt_repaid: u64,
    pub collateral_received: u64,
    pub bonus: u64,
    pub timestamp: i64,
}

#[event]
pub struct PartialLiquidation {
    pub position_id: u64,
    pub liquidator: Pubkey,
    pub debt_repaid: u64,
    pub remaining_debt: u64,
    pub timestamp: i64,
}

#[event]
pub struct LiquidationBonusUpdated {
    pub bonus_bps: u16,
    pub timestamp: i64,
}

#[event]
pub struct CloseFactorUpdated {
    pub close_factor_bps: u16,
    pub timestamp: i64,
}

#[event]
pub struct EnginePauseToggled {
    pub paused: bool,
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
pub enum LiquidationError {
    #[msg("Unauthorized access")]
    Unauthorized,
    #[msg("Liquidation engine is paused")]
    EnginePaused,
    #[msg("Position is not liquidatable")]
    NotLiquidatable,
    #[msg("Zero amount")]
    ZeroAmount,
    #[msg("Exceeds close factor")]
    ExceedsCloseFactor,
    #[msg("Bonus too high")]
    BonusTooHigh,
    #[msg("Invalid close factor")]
    InvalidCloseFactor,
}
