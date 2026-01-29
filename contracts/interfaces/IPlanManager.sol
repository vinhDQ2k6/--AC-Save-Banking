// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {DataTypes} from "../types/DataTypes.sol";

/// @title IPlanManager
/// @notice Interface for managing saving plans
/// @dev Implements Interface Segregation Principle (ISP) - focused on plan operations only
///
/// FEYNMAN EXPLANATION - INTERFACE SEGREGATION:
/// ────────────────────────────────────────────────────────────────────────
/// Instead of one giant interface with 15 functions, we split into focused ones:
/// - IPlanManager: Create/update plans (admin operations)
/// - IDepositManager: Open deposits (user operations)
/// - IWithdrawalHandler: Withdraw funds (user operations)
/// - IRenewalHandler: Renew deposits (user/system operations)
///
/// Why? A frontend that only needs to read plans shouldn't need to know
/// about withdrawal functions. Each client uses only what it needs.
/// ────────────────────────────────────────────────────────────────────────

interface IPlanManager {
    // ═══════════════════════════════════════════════════════════════════════
    // ADMIN FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Create a new saving plan
    /// @dev Only callable by contract owner
    /// @param termLengthInDays How long deposits are locked
    /// @param annualRateBasisPoints Yearly rate (800 = 8%)
    /// @param minimumDepositAmount Minimum deposit (0 = no minimum)
    /// @param maximumDepositAmount Maximum deposit (0 = no maximum)
    /// @param earlyPenaltyBasisPoints Penalty for early withdrawal (500 = 5%)
    /// @return planId The newly created plan's ID
    function createPlan(
        uint16 termLengthInDays,
        uint16 annualRateBasisPoints,
        uint256 minimumDepositAmount,
        uint256 maximumDepositAmount,
        uint16 earlyPenaltyBasisPoints
    ) external returns (uint256 planId);

    /// @notice Update an existing plan's parameters
    /// @dev Does NOT affect existing deposits (snapshot protection)
    /// @param planId Which plan to update
    /// @param annualRateBasisPoints New yearly rate
    /// @param minimumDepositAmount New minimum deposit
    /// @param maximumDepositAmount New maximum deposit
    /// @param earlyPenaltyBasisPoints New early penalty rate
    /// @param isEnabled Whether plan accepts new deposits
    function updatePlan(
        uint256 planId,
        uint16 annualRateBasisPoints,
        uint256 minimumDepositAmount,
        uint256 maximumDepositAmount,
        uint16 earlyPenaltyBasisPoints,
        bool isEnabled
    ) external;

    // ═══════════════════════════════════════════════════════════════════════
    // VIEW FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Get plan details
    /// @param planId The plan to query
    /// @return plan The plan's data
    function getPlan(uint256 planId) external view returns (DataTypes.Plan memory plan);
}
