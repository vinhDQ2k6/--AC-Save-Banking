// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title Errors
/// @notice All custom errors for the Saving Banking protocol
/// @dev Custom errors save ~50 gas per revert compared to require(msg) strings
///
/// FEYNMAN EXPLANATION - WHY CUSTOM ERRORS?
/// ────────────────────────────────────────────────────────────────────────
/// OLD WAY (expensive):
///   require(amount >= minimum, "Amount below minimum");
///   → Stores the string "Amount below minimum" in bytecode
///   → Every character costs gas to deploy AND to revert
///
/// NEW WAY (cheap):
///   if (amount < minimum) revert DepositAmountBelowMinimum(amount, minimum);
///   → Just an error selector (4 bytes) + parameters
///   → Parameters help debugging: "What was the amount? What was minimum?"
///
/// Bonus: Off-chain tools can decode errors for better UX!
/// ────────────────────────────────────────────────────────────────────────

library Errors {
    // ═══════════════════════════════════════════════════════════════════════
    // PLAN VALIDATION ERRORS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Thrown when trying to use a plan that doesn't exist
    /// @param requestedPlanId The plan ID that was requested
    error PlanDoesNotExist(uint256 requestedPlanId);
    
    /// @notice Thrown when plan exists but is disabled
    /// @param planId The disabled plan's ID
    error PlanIsNotEnabled(uint256 planId);
    
    /// @notice Thrown when term length is invalid (0 or too long)
    /// @param termLengthInDays The invalid term length
    /// @param reason Human-readable explanation
    error PlanTermLengthInvalid(uint16 termLengthInDays, string reason);
    
    /// @notice Thrown when APR exceeds maximum allowed (99.99% = 9999 bps)
    /// @param rateBasisPoints The invalid rate
    /// @param maximumAllowed The max allowed rate (9999)
    error PlanAnnualRateTooHigh(uint16 rateBasisPoints, uint16 maximumAllowed);

    // ═══════════════════════════════════════════════════════════════════════
    // DEPOSIT VALIDATION ERRORS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Thrown when deposit ID doesn't exist
    /// @param requestedDepositId The non-existent deposit ID
    error DepositDoesNotExist(uint256 requestedDepositId);
    
    /// @notice Thrown when deposit amount is below plan's minimum
    /// @param attemptedAmount What the user tried to deposit
    /// @param minimumRequired The plan's minimum deposit
    error DepositAmountBelowMinimum(uint256 attemptedAmount, uint256 minimumRequired);
    
    /// @notice Thrown when deposit amount exceeds plan's maximum
    /// @param attemptedAmount What the user tried to deposit
    /// @param maximumAllowed The plan's maximum deposit
    error DepositAmountAboveMaximum(uint256 attemptedAmount, uint256 maximumAllowed);
    
    /// @notice Thrown when trying to operate on non-active deposit
    /// @param depositId The deposit's ID
    /// @param currentStatus The deposit's current status (see DepositStatus enum)
    error DepositIsNotActive(uint256 depositId, uint8 currentStatus);
    
    /// @notice Thrown when trying to withdraw/renew before maturity
    /// @param currentTimestamp Current block.timestamp
    /// @param maturityTimestamp When the deposit matures
    error DepositNotYetMatured(uint256 currentTimestamp, uint256 maturityTimestamp);
    
    /// @notice Thrown when auto-renew is called before grace period ends
    /// @param currentTimestamp Current block.timestamp
    /// @param gracePeriodEndsAt When grace period expires
    error DepositStillInGracePeriod(uint256 currentTimestamp, uint256 gracePeriodEndsAt);

    // ═══════════════════════════════════════════════════════════════════════
    // ACCESS CONTROL ERRORS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Thrown when caller is not the deposit's NFT owner
    /// @param caller Who attempted the action
    /// @param actualOwner Who actually owns the deposit NFT
    error CallerIsNotDepositOwner(address caller, address actualOwner);
    
    /// @notice Thrown when non-SavingCore calls VaultManager restricted functions
    /// @param caller Who attempted the action
    /// @param authorizedCaller The SavingCore contract address
    error CallerIsNotSavingCore(address caller, address authorizedCaller);

    // ═══════════════════════════════════════════════════════════════════════
    // VAULT OPERATION ERRORS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Thrown when vault doesn't have enough balance for payout
    /// @param requestedAmount How much was needed
    /// @param availableBalance How much is in the vault
    error VaultInsufficientLiquidity(uint256 requestedAmount, uint256 availableBalance);
    
    /// @notice Thrown when vault operations are called while paused
    error VaultOperationsArePaused();

    // ═══════════════════════════════════════════════════════════════════════
    // GENERAL VALIDATION ERRORS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Thrown when a zero address is provided where it's not allowed
    /// @param parameterName Which parameter was invalid
    error ZeroAddressNotAllowed(string parameterName);
    
    /// @notice Thrown when amount must be > 0 but 0 was provided
    error AmountMustBeGreaterThanZero();
}
