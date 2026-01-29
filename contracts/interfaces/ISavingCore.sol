// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {DataTypes} from "../types/DataTypes.sol";

/// @title ISavingCore
/// @notice Main interface for the SavingCore contract
/// @dev Combines all segregated interfaces for convenience
///      Clients can use specific interfaces (IPlanManager, etc.) or this combined one

interface ISavingCore {
    // ═══════════════════════════════════════════════════════════════════════
    // EVENTS
    // ═══════════════════════════════════════════════════════════════════════
    
    event PlanCreated(uint256 indexed planId, uint16 termLengthInDays, uint16 annualRateBasisPoints);
    event PlanUpdated(
        uint256 indexed planId,
        uint16 termLengthInDays,
        uint16 annualRateBasisPoints,
        uint256 minimumDepositAmount,
        uint256 maximumDepositAmount,
        uint16 earlyPenaltyBasisPoints,
        bool isEnabled
    );
    event DepositOpened(
        uint256 indexed depositId,
        address indexed depositor,
        uint256 planId,
        uint256 principalAmount,
        uint256 maturityTimestamp,
        uint16 annualRateSnapshot
    );
    event Withdrawn(
        uint256 indexed depositId,
        address indexed depositor,
        uint256 principalAmount,
        uint256 interestAmount,
        bool wasEarlyWithdrawal
    );
    event Renewed(
        uint256 indexed oldDepositId,
        uint256 indexed newDepositId,
        uint256 newPrincipalAmount,
        uint256 newPlanId
    );

    // ═══════════════════════════════════════════════════════════════════════
    // ADMIN FUNCTIONS (Plan Management)
    // ═══════════════════════════════════════════════════════════════════════
    
    function createPlan(
        uint16 termLengthInDays,
        uint16 annualRateBasisPoints,
        uint256 minimumDepositAmount,
        uint256 maximumDepositAmount,
        uint16 earlyPenaltyBasisPoints
    ) external returns (uint256 planId);

    function updatePlan(
        uint256 planId,
        uint16 annualRateBasisPoints,
        uint256 minimumDepositAmount,
        uint256 maximumDepositAmount,
        uint16 earlyPenaltyBasisPoints,
        bool isEnabled
    ) external;

    // ═══════════════════════════════════════════════════════════════════════
    // USER FUNCTIONS (Deposit Operations)
    // ═══════════════════════════════════════════════════════════════════════
    
    function openDeposit(uint256 planId, uint256 amount) external returns (uint256 depositId);
    
    function withdrawAtMaturity(uint256 depositId) external returns (uint256 principalAmount, uint256 interestAmount);
    
    function withdrawEarly(uint256 depositId) external returns (uint256 amountAfterPenalty, uint256 penaltyAmount);
    
    function renewDepositIntoNewPlan(uint256 depositId, uint256 newPlanId) external returns (uint256 newDepositId);
    
    function triggerAutoRenewal(uint256 depositId) external returns (uint256 newDepositId);

    // ═══════════════════════════════════════════════════════════════════════
    // VIEW FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════════
    
    function token() external view returns (address);
    function vault() external view returns (address);
    function gracePeriod() external view returns (uint256);
    function getPlan(uint256 planId) external view returns (DataTypes.Plan memory);
    function getDeposit(uint256 depositId) external view returns (DataTypes.Deposit memory);
    function calculateMaturityTimestamp(uint256 depositId) external view returns (uint256);
}
