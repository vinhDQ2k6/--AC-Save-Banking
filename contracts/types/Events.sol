// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title Events
/// @notice All events for the Saving Banking protocol
/// @dev Events are emitted to blockchain logs for off-chain tracking
///
/// FEYNMAN EXPLANATION - WHAT ARE EVENTS?
/// ────────────────────────────────────────────────────────────────────────
/// Events are like receipts from the blockchain:
/// - They don't cost much gas (just log storage, not contract storage)
/// - They're indexed so you can search/filter them efficiently
/// - Off-chain apps (like a frontend) listen to these to update UI
///
/// Example: When someone opens a deposit:
/// 1. Contract emits DepositOpened event
/// 2. Frontend catches it and shows "Your deposit was created!"
/// 3. The Graph indexes it for historical queries
///
/// `indexed` keyword: Makes a field searchable
/// - Up to 3 indexed fields per event
/// - Use for: IDs, addresses (things you'll filter by)
/// - Don't use for: large values like amounts (wastes gas)
/// ────────────────────────────────────────────────────────────────────────

library Events {
    // ═══════════════════════════════════════════════════════════════════════
    // PLAN EVENTS - Admin creates/updates saving products
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Emitted when admin creates a new saving plan
    /// @param planId Unique identifier for the new plan
    /// @param termLengthInDays How many days deposits are locked
    /// @param annualRateBasisPoints Yearly interest rate (800 = 8%)
    event PlanCreated(
        uint256 indexed planId,
        uint16 termLengthInDays,
        uint16 annualRateBasisPoints
    );
    
    /// @notice Emitted when admin updates an existing plan
    /// @dev Does NOT affect existing deposits (they have snapshot protection)
    /// @param planId Which plan was updated
    /// @param termLengthInDays Updated term length (cannot change for existing)
    /// @param annualRateBasisPoints New interest rate
    /// @param minimumDepositAmount New minimum deposit
    /// @param maximumDepositAmount New maximum deposit
    /// @param earlyPenaltyBasisPoints New early withdrawal penalty
    /// @param isEnabled Whether plan accepts new deposits
    event PlanUpdated(
        uint256 indexed planId,
        uint16 termLengthInDays,
        uint16 annualRateBasisPoints,
        uint256 minimumDepositAmount,
        uint256 maximumDepositAmount,
        uint16 earlyPenaltyBasisPoints,
        bool isEnabled
    );

    // ═══════════════════════════════════════════════════════════════════════
    // DEPOSIT EVENTS - User savings lifecycle
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Emitted when user opens a new term deposit
    /// @param depositId Unique NFT token ID for this deposit
    /// @param depositor Who opened the deposit
    /// @param planId Which saving plan was used
    /// @param principalAmount How much was deposited
    /// @param maturityTimestamp When the deposit can be withdrawn
    /// @param annualRateSnapshot The APR locked in at opening
    event DepositOpened(
        uint256 indexed depositId,
        address indexed depositor,
        uint256 planId,
        uint256 principalAmount,
        uint256 maturityTimestamp,
        uint16 annualRateSnapshot
    );
    
    /// @notice Emitted when deposit is withdrawn (at maturity OR early)
    /// @param depositId Which deposit was withdrawn
    /// @param depositor Who received the funds
    /// @param principalAmount Original deposit amount
    /// @param interestAmount Interest earned (0 if early withdrawal)
    /// @param wasEarlyWithdrawal True if withdrawn before maturity
    event DepositWithdrawn(
        uint256 indexed depositId,
        address indexed depositor,
        uint256 principalAmount,
        uint256 interestAmount,
        bool wasEarlyWithdrawal
    );
    
    /// @notice Emitted when deposit is renewed into a new term
    /// @param oldDepositId The original deposit that was renewed
    /// @param newDepositId The new deposit that was created
    /// @param newPrincipalAmount Old principal + interest (compound)
    /// @param newPlanId Which plan the new deposit uses
    event DepositRenewed(
        uint256 indexed oldDepositId,
        uint256 indexed newDepositId,
        uint256 newPrincipalAmount,
        uint256 newPlanId
    );

    // ═══════════════════════════════════════════════════════════════════════
    // VAULT EVENTS - Liquidity pool management
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Emitted when admin adds funds to the vault
    /// @param amount How much was added
    /// @param newTotalBalance Updated vault balance after funding
    event VaultFunded(uint256 amount, uint256 newTotalBalance);
    
    /// @notice Emitted when admin withdraws from the vault
    /// @param amount How much was withdrawn
    /// @param newTotalBalance Updated vault balance after withdrawal
    event VaultWithdrawn(uint256 amount, uint256 newTotalBalance);
    
    /// @notice Emitted when fee receiver address is changed
    /// @param newFeeReceiver The new address receiving penalty fees
    event FeeReceiverUpdated(address indexed newFeeReceiver);
}
