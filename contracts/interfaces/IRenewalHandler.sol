// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title IRenewalHandler
/// @notice Interface for deposit renewal operations
/// @dev Part of Interface Segregation - handles manual and auto renewals

interface IRenewalHandler {
    // ═══════════════════════════════════════════════════════════════════════
    // RENEWAL FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Manually renew deposit into a new plan
    /// @dev Only callable by NFT owner after maturity date
    ///      Interest is compounded (added to principal)
    /// @param depositId Which deposit to renew
    /// @param newPlanId Which plan to renew into (can be same or different)
    /// @return newDepositId The new deposit's NFT token ID
    ///
    /// @custom:example
    ///   Old deposit: $1,000 + $6.58 interest
    ///   New deposit: $1,006.58 principal (compound interest!)
    function renewDepositIntoNewPlan(
        uint256 depositId, 
        uint256 newPlanId
    ) external returns (uint256 newDepositId);

    /// @notice Trigger automatic renewal after grace period
    /// @dev Callable by ANYONE after grace period expires
    ///      Uses same plan with original snapshot APR (protects user)
    /// @param depositId Which deposit to auto-renew
    /// @return newDepositId The new deposit's NFT token ID
    ///
    /// @custom:flow
    ///   1. User's deposit matures
    ///   2. User has 3 days (grace period) to decide
    ///   3. If no action, anyone can call this to auto-renew
    ///   4. New deposit keeps original APR (even if plan changed!)
    function triggerAutoRenewal(uint256 depositId) 
        external 
        returns (uint256 newDepositId);
}
