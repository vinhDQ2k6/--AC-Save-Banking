// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title DataTypes
/// @notice All data structures for the Saving Banking protocol
/// @dev Storage-optimized structs with proper field packing
///
/// FEYNMAN EXPLANATION - STORAGE OPTIMIZATION:
/// ────────────────────────────────────────────────────────────────────────
/// Ethereum stores data in "slots" of 32 bytes each. Writing to a new slot
/// costs ~20,000 gas. By packing smaller values together, we use fewer slots!
///
/// Example: Plan struct
/// BEFORE (7 slots = 224 bytes = expensive!):
///   uint256 planId      → 32 bytes (slot 1)
///   uint32 tenorDays    → 32 bytes (slot 2) - wasted 28 bytes!
///   uint16 aprBps       → 32 bytes (slot 3) - wasted 30 bytes!
///   ...etc
///
/// AFTER (3 slots = 96 bytes = cheap!):
///   Slot 1: planId(4) + tenorDays(2) + apr(2) + penalty(2) + enabled(1) = 11 bytes
///   Slot 2: minDeposit = 32 bytes
///   Slot 3: maxDeposit = 32 bytes
///
/// Result: 57% storage reduction → ~20-30% gas savings per operation!
/// ────────────────────────────────────────────────────────────────────────

library DataTypes {
    // ═══════════════════════════════════════════════════════════════════════
    // PLAN STRUCTURE - Saving plan configuration set by admin
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Saving plan configuration
    /// @dev Packed into 3 storage slots (reduced from 7 slots = 57% savings!)
    ///
    /// What is a Plan?
    /// ───────────────────────────────────────────────────────────────────
    /// Think of it like a bank's savings product offering:
    /// "12-month Fixed Deposit at 8% APR, minimum $1,000, max $100,000"
    ///
    /// - termLengthInDays: How long money is locked (e.g., 30, 90, 365 days)
    /// - annualRateBasisPoints: Yearly interest rate (800 = 8%)
    /// - earlyPenaltyBasisPoints: Fee if withdrawn early (500 = 5%)
    /// ───────────────────────────────────────────────────────────────────
    struct Plan {
        // ─── Slot 1: Packed identifiers and rates (11 bytes used) ───
        uint32 planId;                    // Unique ID. Max 4.2 billion plans
        uint16 termLengthInDays;          // Lock period. Max 179 years (65535 days)
        uint16 annualRateBasisPoints;     // Interest rate. Max 655.35% (unlikely!)
        uint16 earlyPenaltyBasisPoints;   // Early withdrawal fee. Max 655.35%
        bool isEnabled;                   // Can new deposits use this plan?
        // 21 bytes padding (optimized by EVM)
        
        // ─── Slot 2: Minimum deposit amount (32 bytes) ───
        uint256 minimumDepositAmount;     // 0 means no minimum
        
        // ─── Slot 3: Maximum deposit amount (32 bytes) ───
        uint256 maximumDepositAmount;     // 0 means no maximum
    }

    // ═══════════════════════════════════════════════════════════════════════
    // DEPOSIT STATUS - Lifecycle of a deposit certificate
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Possible states of a deposit certificate
    /// @dev Used to prevent double-withdrawals and track history
    ///
    /// Lifecycle diagram:
    /// ┌──────────┐     withdraw at     ┌────────────────────┐
    /// │  Active  │ ─────maturity────→  │ WithdrawnAtMaturity│
    /// └────┬─────┘                     └────────────────────┘
    ///      │
    ///      │ withdraw early
    ///      ▼
    /// ┌────────────────┐
    /// │ WithdrawnEarly │
    /// └────────────────┘
    ///      │
    ///      │ renew manually
    ///      ▼
    /// ┌─────────────────┐
    /// │ RenewedManually │ ──→ New Active deposit created
    /// └─────────────────┘
    ///      │
    ///      │ auto-renew (after grace period)
    ///      ▼
    /// ┌─────────────────────┐
    /// │ RenewedAutomatically│ ──→ New Active deposit created
    /// └─────────────────────┘
    enum DepositStatus {
        Active,                 // 0: Currently locked, earning interest
        WithdrawnAtMaturity,    // 1: Withdrawn after term ended (got full interest)
        WithdrawnEarly,         // 2: Withdrawn before maturity (paid penalty)
        RenewedManually,        // 3: Owner chose to renew into new term
        RenewedAutomatically    // 4: System renewed after grace period expired
    }

    // ═══════════════════════════════════════════════════════════════════════
    // DEPOSIT STRUCTURE - User's savings certificate (represented as NFT)
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice Deposit certificate data (each deposit is an ERC721 NFT)
    /// @dev Packed into 5 storage slots (reduced from 6 slots = 17% savings)
    ///
    /// What is a Deposit?
    /// ───────────────────────────────────────────────────────────────────
    /// When you open a savings account at a bank, you get a certificate.
    /// This struct IS that certificate, stored on-chain as an NFT!
    ///
    /// Key feature: SNAPSHOT PROTECTION
    /// ─────────────────────────────────
    /// When you open a deposit, we "snapshot" the APR and penalty rate.
    /// Even if admin changes the plan later, YOUR deposit keeps the original rates!
    /// This protects users from unfair mid-term changes.
    ///
    /// Why no maturityAt field?
    /// ─────────────────────────
    /// BEFORE: We stored both startAt AND maturityAt (wasted 32 bytes!)
    /// AFTER:  We calculate maturity = startAt + (plan.termDays * 1 day)
    /// Same result, less storage, cheaper gas!
    /// ───────────────────────────────────────────────────────────────────
    struct Deposit {
        // ─── Slot 1: Packed identifiers and snapshots (15 bytes used) ───
        uint64 depositId;                 // NFT token ID. Max 18 quintillion
        uint32 planId;                    // Which plan was used
        uint16 annualRateSnapshot;        // APR at time of deposit (protected!)
        uint16 penaltyRateSnapshot;       // Penalty rate at time of deposit
        DepositStatus status;             // Current lifecycle state (1 byte)
        // 17 bytes padding
        
        // ─── Slot 2: Depositor address (20 bytes) ───
        address depositor;                // Who owns this deposit (NFT owner)
        
        // ─── Slot 3: Principal amount (32 bytes) ───
        uint256 principalAmount;          // How much was deposited
        
        // ─── Slot 4: Timestamp when opened (32 bytes) ───
        uint256 openedAtTimestamp;        // block.timestamp when created
        
        // NOTE: maturityAt is CALCULATED, not stored!
        // Use: openedAtTimestamp + (plan.termLengthInDays * 1 days)
    }
}
