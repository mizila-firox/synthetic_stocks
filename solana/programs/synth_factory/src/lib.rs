use anchor_lang::prelude::*;
use anchor_spl::{
    associated_token::AssociatedToken,
    token::{burn, mint_to, Burn, Mint, MintTo, Token, TokenAccount},
};

declare_id!("SynFac1111111111111111111111111111111111111");

/// Synthetic Token Factory Program
///
/// Creates and manages SPL tokens representing synthetic stocks.
/// Each stock has a corresponding SPL token that can be minted
/// when users deposit collateral.

#[program]
pub mod synth_factory {
    use super::*;

    /// Initialize the factory state
    pub fn initialize(ctx: Context<Initialize>) -> Result<()> {
        let factory = &mut ctx.accounts.factory;
        factory.admin = ctx.accounts.admin.key();
        factory.collateral_vault = Pubkey::default();
        factory.token_count = 0;
        factory.total_minted = 0;
        factory.total_burned = 0;
        factory.bump = ctx.bumps.factory;

        emit!(FactoryInitialized {
            admin: factory.admin,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Set the authorized collateral vault
    pub fn set_collateral_vault(
        ctx: Context<SetCollateralVault>,
        collateral_vault: Pubkey,
    ) -> Result<()> {
        let factory = &mut ctx.accounts.factory;
        factory.collateral_vault = collateral_vault;

        emit!(CollateralVaultSet {
            collateral_vault,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Create a new synthetic token for a stock
    pub fn create_synthetic_token(
        ctx: Context<CreateSyntheticToken>,
        symbol: [u8; 8],
        name: String,
        uri: String,
    ) -> Result<()> {
        let factory = &mut ctx.accounts.factory;
        let synth_info = &mut ctx.accounts.synth_info;

        synth_info.symbol = symbol;
        synth_info.mint = ctx.accounts.mint.key();
        synth_info.total_supply = 0;
        synth_info.bump = ctx.bumps.synth_info;
        synth_info.created_at = Clock::get()?.unix_timestamp;

        factory.token_count += 1;

        // Note: In production, would create Metaplex metadata here
        // using mpl_token_metadata CPI

        emit!(SyntheticTokenCreated {
            symbol,
            mint: ctx.accounts.mint.key(),
            name: name.clone(),
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Mint synthetic tokens (called by collateral vault)
    pub fn mint_synthetic(ctx: Context<MintSynthetic>, amount: u64) -> Result<()> {
        let factory = &mut ctx.accounts.factory;
        let synth_info = &mut ctx.accounts.synth_info;

        // Verify caller is the authorized collateral vault
        require!(
            ctx.accounts.authority.key() == factory.collateral_vault,
            SynthFactoryError::UnauthorizedMinter
        );

        // Create PDA signer seeds
        let symbol = synth_info.symbol;
        let bump = synth_info.bump;
        let signer_seeds: &[&[&[u8]]] = &[&[b"synth_info", &symbol, &[bump]]];

        // Mint tokens
        mint_to(
            CpiContext::new_with_signer(
                ctx.accounts.token_program.to_account_info(),
                MintTo {
                    mint: ctx.accounts.mint.to_account_info(),
                    to: ctx.accounts.destination.to_account_info(),
                    authority: ctx.accounts.synth_info.to_account_info(),
                },
                signer_seeds,
            ),
            amount,
        )?;

        synth_info.total_supply += amount;
        factory.total_minted += amount;

        emit!(SyntheticMinted {
            symbol,
            amount,
            recipient: ctx.accounts.destination.key(),
            new_supply: synth_info.total_supply,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Burn synthetic tokens (called by collateral vault)
    pub fn burn_synthetic(ctx: Context<BurnSynthetic>, amount: u64) -> Result<()> {
        let factory = &mut ctx.accounts.factory;
        let synth_info = &mut ctx.accounts.synth_info;

        // Verify caller is the authorized collateral vault
        require!(
            ctx.accounts.authority.key() == factory.collateral_vault,
            SynthFactoryError::UnauthorizedMinter
        );

        // Burn tokens
        burn(
            CpiContext::new(
                ctx.accounts.token_program.to_account_info(),
                Burn {
                    mint: ctx.accounts.mint.to_account_info(),
                    from: ctx.accounts.source.to_account_info(),
                    authority: ctx.accounts.token_owner.to_account_info(),
                },
            ),
            amount,
        )?;

        synth_info.total_supply -= amount;
        factory.total_burned += amount;

        emit!(SyntheticBurned {
            symbol: synth_info.symbol,
            amount,
            from: ctx.accounts.source.key(),
            new_supply: synth_info.total_supply,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    /// Transfer admin
    pub fn transfer_admin(ctx: Context<TransferAdmin>, new_admin: Pubkey) -> Result<()> {
        let factory = &mut ctx.accounts.factory;
        let old_admin = factory.admin;
        factory.admin = new_admin;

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
        space = 8 + Factory::INIT_SPACE,
        seeds = [b"factory"],
        bump,
    )]
    pub factory: Account<'info, Factory>,

    #[account(mut)]
    pub admin: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct SetCollateralVault<'info> {
    #[account(
        mut,
        seeds = [b"factory"],
        bump = factory.bump,
        has_one = admin @ SynthFactoryError::Unauthorized,
    )]
    pub factory: Account<'info, Factory>,

    pub admin: Signer<'info>,
}

#[derive(Accounts)]
#[instruction(symbol: [u8; 8])]
pub struct CreateSyntheticToken<'info> {
    #[account(
        mut,
        seeds = [b"factory"],
        bump = factory.bump,
        has_one = admin @ SynthFactoryError::Unauthorized,
    )]
    pub factory: Account<'info, Factory>,

    #[account(
        init,
        payer = admin,
        space = 8 + SynthInfo::INIT_SPACE,
        seeds = [b"synth_info", &symbol],
        bump,
    )]
    pub synth_info: Account<'info, SynthInfo>,

    #[account(
        init,
        payer = admin,
        mint::decimals = 8,
        mint::authority = synth_info,
        seeds = [b"synth_mint", &symbol],
        bump,
    )]
    pub mint: Account<'info, Mint>,

    #[account(mut)]
    pub admin: Signer<'info>,

    pub token_program: Program<'info, Token>,
    pub system_program: Program<'info, System>,
    pub rent: Sysvar<'info, Rent>,
}

#[derive(Accounts)]
pub struct MintSynthetic<'info> {
    #[account(
        mut,
        seeds = [b"factory"],
        bump = factory.bump,
    )]
    pub factory: Account<'info, Factory>,

    #[account(
        mut,
        seeds = [b"synth_info", &synth_info.symbol],
        bump = synth_info.bump,
    )]
    pub synth_info: Account<'info, SynthInfo>,

    #[account(
        mut,
        seeds = [b"synth_mint", &synth_info.symbol],
        bump,
    )]
    pub mint: Account<'info, Mint>,

    #[account(mut)]
    pub destination: Account<'info, TokenAccount>,

    /// The collateral vault program calling this
    pub authority: Signer<'info>,

    pub token_program: Program<'info, Token>,
}

#[derive(Accounts)]
pub struct BurnSynthetic<'info> {
    #[account(
        mut,
        seeds = [b"factory"],
        bump = factory.bump,
    )]
    pub factory: Account<'info, Factory>,

    #[account(
        mut,
        seeds = [b"synth_info", &synth_info.symbol],
        bump = synth_info.bump,
    )]
    pub synth_info: Account<'info, SynthInfo>,

    #[account(
        mut,
        seeds = [b"synth_mint", &synth_info.symbol],
        bump,
    )]
    pub mint: Account<'info, Mint>,

    #[account(mut)]
    pub source: Account<'info, TokenAccount>,

    /// The owner of the token account
    pub token_owner: Signer<'info>,

    /// The collateral vault program calling this
    pub authority: Signer<'info>,

    pub token_program: Program<'info, Token>,
}

#[derive(Accounts)]
pub struct TransferAdmin<'info> {
    #[account(
        mut,
        seeds = [b"factory"],
        bump = factory.bump,
        has_one = admin @ SynthFactoryError::Unauthorized,
    )]
    pub factory: Account<'info, Factory>,

    pub admin: Signer<'info>,
}

// ============ State ============

#[account]
#[derive(InitSpace)]
pub struct Factory {
    /// Admin authority
    pub admin: Pubkey,
    /// Authorized collateral vault
    pub collateral_vault: Pubkey,
    /// Total tokens created
    pub token_count: u32,
    /// Total tokens minted (all time)
    pub total_minted: u64,
    /// Total tokens burned (all time)
    pub total_burned: u64,
    /// PDA bump
    pub bump: u8,
}

#[account]
#[derive(InitSpace)]
pub struct SynthInfo {
    /// Stock symbol
    pub symbol: [u8; 8],
    /// SPL token mint
    pub mint: Pubkey,
    /// Current total supply
    pub total_supply: u64,
    /// PDA bump
    pub bump: u8,
    /// Creation timestamp
    pub created_at: i64,
}

// ============ Events ============

#[event]
pub struct FactoryInitialized {
    pub admin: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct CollateralVaultSet {
    pub collateral_vault: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct SyntheticTokenCreated {
    pub symbol: [u8; 8],
    pub mint: Pubkey,
    pub name: String,
    pub timestamp: i64,
}

#[event]
pub struct SyntheticMinted {
    pub symbol: [u8; 8],
    pub amount: u64,
    pub recipient: Pubkey,
    pub new_supply: u64,
    pub timestamp: i64,
}

#[event]
pub struct SyntheticBurned {
    pub symbol: [u8; 8],
    pub amount: u64,
    pub from: Pubkey,
    pub new_supply: u64,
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
pub enum SynthFactoryError {
    #[msg("Unauthorized access")]
    Unauthorized,
    #[msg("Unauthorized minter")]
    UnauthorizedMinter,
    #[msg("Token already exists")]
    TokenExists,
    #[msg("Token not found")]
    TokenNotFound,
    #[msg("Insufficient balance")]
    InsufficientBalance,
}
