// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title IWithdrawalHandler
/// @notice Interface for withdrawal operations
/// @dev Part of Interface Segregation - handles maturity and early withdrawals

interface IWithdrawalHandler {
    // ═══════════════════════════════════════════════════════════════════════
    // WITHDRAWAL FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Withdraw deposit at maturity (full principal + interest)
    /// @dev Only callable by NFT owner after maturity date
    /// @param depositId Which deposit to withdraw
    /// @return principalAmount The original deposit amount
    /// @return interestAmount The earned interest
    ///
    /// @custom:example
    ///   Deposit: $1,000 at 8% APR for 30 days
    ///   Result: principal=$1,000, interest=~$6.58
    ///   User receives: $1,006.58
    function withdrawAtMaturity(uint256 depositId) 
        external 
        returns (uint256 principalAmount, uint256 interestAmount);

    /// @notice Withdraw deposit early (principal minus penalty, no interest)
    /// @dev Only callable by NFT owner, can be done anytime
    /// @param depositId Which deposit to withdraw
    /// @return amountAfterPenalty What user receives (principal - penalty)
    /// @return penaltyAmount How much was deducted as penalty
    ///
    /// @custom:example
    ///   Deposit: $1,000 with 5% penalty
    ///   Result: amountAfterPenalty=$950, penaltyAmount=$50
    function withdrawEarly(uint256 depositId) 
        external 
        returns (uint256 amountAfterPenalty, uint256 penaltyAmount);
}
