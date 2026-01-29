// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {DataTypes} from "../types/DataTypes.sol";

/// @title IDepositManager
/// @notice Interface for deposit creation and queries
/// @dev Part of Interface Segregation - focused on deposit operations only

interface IDepositManager {
    // ═══════════════════════════════════════════════════════════════════════
    // USER FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Open a new term deposit
    /// @dev User must approve token transfer before calling
    /// @param planId Which saving plan to use
    /// @param amount How much to deposit
    /// @return depositId The new deposit's NFT token ID
    function openDeposit(
        uint256 planId, 
        uint256 amount
    ) external returns (uint256 depositId);

    // ═══════════════════════════════════════════════════════════════════════
    // VIEW FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Get deposit details
    /// @param depositId The deposit to query
    /// @return deposit The deposit's data
    function getDeposit(uint256 depositId) external view returns (DataTypes.Deposit memory deposit);
    
    /// @notice Calculate when a deposit matures
    /// @dev Calculates dynamically: openedAt + (plan.termDays * 1 day)
    /// @param depositId The deposit to check
    /// @return maturityTimestamp Unix timestamp when deposit can be withdrawn
    function calculateMaturityTimestamp(uint256 depositId) external view returns (uint256 maturityTimestamp);
}
