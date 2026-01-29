// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

// Types & Libraries
import {DataTypes} from "./types/DataTypes.sol";
import {Errors} from "./types/Errors.sol";
import {InterestCalculator} from "./libs/InterestCalculator.sol";
import {PenaltyCalculator} from "./libs/PenaltyCalculator.sol";

// Interfaces (ISP - Interface Segregation Principle)
import {IPlanManager} from "./interfaces/IPlanManager.sol";
import {IDepositManager} from "./interfaces/IDepositManager.sol";
import {IWithdrawalHandler} from "./interfaces/IWithdrawalHandler.sol";
import {IRenewalHandler} from "./interfaces/IRenewalHandler.sol";
import {IVaultManager} from "./interfaces/IVaultManager.sol";

/// @title SavingCore
/// @author AC Capstone Project
/// @notice Core logic for term deposit savings with NFT certificates
/// @dev Main contract implementing all saving operations
///
/// ╔═══════════════════════════════════════════════════════════════════════════╗
/// ║                         ARCHITECTURE OVERVIEW                             ║
/// ╠═══════════════════════════════════════════════════════════════════════════╣
/// ║                                                                           ║
/// ║  This contract is like a digital bank for term deposits:                 ║
/// ║                                                                           ║
/// ║  1. PLANS (set by Admin)                                                 ║
/// ║     └── Product offerings like "90-day deposit at 8% APR"                ║
/// ║                                                                           ║
/// ║  2. DEPOSITS (created by Users)                                          ║
/// ║     └── Each deposit = 1 NFT certificate (proof of ownership)            ║
/// ║                                                                           ║
/// ║  3. VAULT (managed by VaultManager contract)                             ║
/// ║     └── Pool of funds to pay interest (admin must fund this!)            ║
/// ║                                                                           ║
/// ║  KEY FEATURES:                                                            ║
/// ║  • Snapshot Protection: APR/penalty locked when you deposit              ║
/// ║  • NFT Certificates: Each deposit is tradeable on-chain                  ║
/// ║  • Grace Period: Time to decide before auto-renewal kicks in             ║
/// ║                                                                           ║
/// ╚═══════════════════════════════════════════════════════════════════════════╝

contract SavingCore is 
    ERC721, 
    Ownable,
    IPlanManager,
    IDepositManager,
    IWithdrawalHandler,
    IRenewalHandler 
{
    using SafeERC20 for IERC20;

    // ═══════════════════════════════════════════════════════════════════════
    // STATE VARIABLES
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice The stablecoin token used for deposits (e.g., USDC)
    /// @dev Immutable because changing tokens mid-contract would be catastrophic
    IERC20 private immutable _depositToken;
    
    /// @notice The vault contract that manages liquidity for interest payouts
    IVaultManager public vaultManager;
    
    /// @notice Time after maturity before auto-renewal can be triggered
    /// @dev Default 3 days; can be changed by admin
    uint256 public autoRenewalGracePeriod = 3 days;

    /// @notice Counter for generating unique plan IDs (starts at 1)
    uint256 private _nextPlanId = 1;
    
    /// @notice Counter for generating unique deposit IDs (starts at 1)
    /// @dev IDs are also used as NFT token IDs
    uint256 private _nextDepositId = 1;

    /// @notice All saving plans created by admin
    /// @dev planId => Plan data
    mapping(uint256 => DataTypes.Plan) private _savingPlans;
    
    /// @notice All deposits created by users
    /// @dev depositId => Deposit data (depositId = NFT tokenId)
    mapping(uint256 => DataTypes.Deposit) private _deposits;

    // ═══════════════════════════════════════════════════════════════════════
    // EVENTS
    // ═══════════════════════════════════════════════════════════════════════
    // Note: Events kept inline for easier reading with legacy interfaces
    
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
    // CONSTRUCTOR
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Initialize the SavingCore contract
    /// @param tokenAddress The stablecoin to use (e.g., USDC address)
    /// @param vaultManagerAddress The VaultManager contract for interest payouts
    /// @param initialOwner Who will own this contract (has admin rights)
    constructor(
        address tokenAddress,
        address vaultManagerAddress,
        address initialOwner
    ) ERC721("Term Deposit Certificate", "TDC") Ownable(initialOwner) {
        // Validate addresses (fail fast, don't deploy broken contract)
        if (tokenAddress == address(0)) {
            revert Errors.ZeroAddressNotAllowed("tokenAddress");
        }
        if (vaultManagerAddress == address(0)) {
            revert Errors.ZeroAddressNotAllowed("vaultManagerAddress");
        }
        
        _depositToken = IERC20(tokenAddress);
        vaultManager = IVaultManager(vaultManagerAddress);
    }

    // ═══════════════════════════════════════════════════════════════════════
    // PLAN MANAGEMENT (IPlanManager)
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @inheritdoc IPlanManager
    /// @dev Creates a new saving plan
    ///
    /// EXAMPLE:
    /// ─────────────────────────────────────────────────────────────────────
    /// createPlan(90, 800, 1000e6, 100000e6, 500)
    ///   → 90-day deposit
    ///   → 8% APR (800 basis points)
    ///   → Min deposit: 1,000 USDC
    ///   → Max deposit: 100,000 USDC
    ///   → 5% early withdrawal penalty
    /// ─────────────────────────────────────────────────────────────────────
    function createPlan(
        uint16 termLengthInDays,
        uint16 annualRateBasisPoints,
        uint256 minimumDepositAmount,
        uint256 maximumDepositAmount,
        uint16 earlyPenaltyBasisPoints
    ) external onlyOwner returns (uint256 planId) {
        // Validate inputs
        if (termLengthInDays == 0) {
            revert Errors.PlanTermLengthInvalid(termLengthInDays, "Term must be > 0 days");
        }
        // Max APR check (99.99% = 9999 basis points)
        // 10000 bps = 100% which is extreme and likely user error
        if (annualRateBasisPoints >= 10000) {
            revert Errors.PlanAnnualRateTooHigh(annualRateBasisPoints, 9999);
        }

        // Generate unique plan ID
        planId = _nextPlanId++;

        // Store the plan (using storage-optimized struct)
        _savingPlans[planId] = DataTypes.Plan({
            planId: uint32(planId),
            termLengthInDays: termLengthInDays,
            annualRateBasisPoints: annualRateBasisPoints,
            earlyPenaltyBasisPoints: earlyPenaltyBasisPoints,
            isEnabled: true,
            minimumDepositAmount: minimumDepositAmount,
            maximumDepositAmount: maximumDepositAmount
        });

        emit PlanCreated(planId, termLengthInDays, annualRateBasisPoints);
    }

    /// @inheritdoc IPlanManager
    /// @dev Updates plan parameters WITHOUT affecting existing deposits
    ///      Existing deposits keep their snapshot rates (user protection)
    function updatePlan(
        uint256 planId,
        uint16 annualRateBasisPoints,
        uint256 minimumDepositAmount,
        uint256 maximumDepositAmount,
        uint16 earlyPenaltyBasisPoints,
        bool isEnabled
    ) external onlyOwner {
        DataTypes.Plan storage plan = _savingPlans[planId];
        
        // Check plan exists
        if (plan.planId == 0) {
            revert Errors.PlanDoesNotExist(planId);
        }
        
        // Validate APR
        if (annualRateBasisPoints >= 10000) {
            revert Errors.PlanAnnualRateTooHigh(annualRateBasisPoints, 9999);
        }

        // Update mutable fields (termLengthInDays intentionally NOT updateable)
        plan.annualRateBasisPoints = annualRateBasisPoints;
        plan.minimumDepositAmount = minimumDepositAmount;
        plan.maximumDepositAmount = maximumDepositAmount;
        plan.earlyPenaltyBasisPoints = earlyPenaltyBasisPoints;
        plan.isEnabled = isEnabled;

        emit PlanUpdated(
            planId,
            plan.termLengthInDays,
            annualRateBasisPoints,
            minimumDepositAmount,
            maximumDepositAmount,
            earlyPenaltyBasisPoints,
            isEnabled
        );
    }

    /// @inheritdoc IPlanManager
    function getPlan(uint256 planId) external view returns (DataTypes.Plan memory) {
        return _savingPlans[planId];
    }

    // ═══════════════════════════════════════════════════════════════════════
    // DEPOSIT MANAGEMENT (IDepositManager)
    // ═══════════════════════════════════════════════════════════════════════

    /// @inheritdoc IDepositManager
    /// @dev Opens a new term deposit and mints an NFT certificate
    ///
    /// FLOW:
    /// ─────────────────────────────────────────────────────────────────────
    /// 1. User approves token transfer: USDC.approve(savingCore, amount)
    /// 2. User calls openDeposit(planId, amount)
    /// 3. Contract:
    ///    - Validates plan exists and is enabled
    ///    - Validates amount within min/max
    ///    - Transfers tokens from user to this contract
    ///    - Creates deposit record with snapshot APR/penalty
    ///    - Mints NFT certificate to user
    /// 4. User now owns an NFT representing their deposit
    /// ─────────────────────────────────────────────────────────────────────
    function openDeposit(
        uint256 planId, 
        uint256 amount
    ) external returns (uint256 depositId) {
        DataTypes.Plan memory plan = _savingPlans[planId];
        
        // Validate plan
        if (plan.planId == 0) {
            revert Errors.PlanDoesNotExist(planId);
        }
        if (!plan.isEnabled) {
            revert Errors.PlanIsNotEnabled(planId);
        }
        
        // Validate amount against plan constraints
        if (plan.minimumDepositAmount > 0 && amount < plan.minimumDepositAmount) {
            revert Errors.DepositAmountBelowMinimum(amount, plan.minimumDepositAmount);
        }
        if (plan.maximumDepositAmount > 0 && amount > plan.maximumDepositAmount) {
            revert Errors.DepositAmountAboveMaximum(amount, plan.maximumDepositAmount);
        }

        // Generate unique deposit ID (also serves as NFT token ID)
        depositId = _nextDepositId++;
        
        // Calculate maturity timestamp for the event
        uint256 maturityTimestamp = block.timestamp + (uint256(plan.termLengthInDays) * 1 days);

        // Create deposit record with SNAPSHOT of current APR and penalty
        // This protects user from future plan changes!
        _deposits[depositId] = DataTypes.Deposit({
            depositId: uint64(depositId),
            planId: uint32(planId),
            annualRateSnapshot: plan.annualRateBasisPoints,
            penaltyRateSnapshot: plan.earlyPenaltyBasisPoints,
            status: DataTypes.DepositStatus.Active,
            depositor: msg.sender,
            principalAmount: amount,
            openedAtTimestamp: block.timestamp
        });

        // Transfer tokens from user to this contract
        _depositToken.safeTransferFrom(msg.sender, address(this), amount);

        // Mint NFT certificate to user (depositId = tokenId)
        _safeMint(msg.sender, depositId);

        emit DepositOpened(
            depositId,
            msg.sender,
            planId,
            amount,
            maturityTimestamp,
            plan.annualRateBasisPoints
        );
    }

    /// @inheritdoc IDepositManager
    function getDeposit(uint256 depositId) external view returns (DataTypes.Deposit memory) {
        return _deposits[depositId];
    }

    /// @inheritdoc IDepositManager
    /// @dev Calculates maturity dynamically instead of storing (saves storage!)
    function calculateMaturityTimestamp(uint256 depositId) public view returns (uint256) {
        DataTypes.Deposit memory deposit = _deposits[depositId];
        if (deposit.depositId == 0) {
            revert Errors.DepositDoesNotExist(depositId);
        }
        
        DataTypes.Plan memory plan = _savingPlans[deposit.planId];
        return deposit.openedAtTimestamp + (uint256(plan.termLengthInDays) * 1 days);
    }

    // ═══════════════════════════════════════════════════════════════════════
    // WITHDRAWALS (IWithdrawalHandler)
    // ═══════════════════════════════════════════════════════════════════════

    /// @inheritdoc IWithdrawalHandler
    /// @dev Withdraw at maturity: user gets principal + full interest
    ///
    /// MATH EXAMPLE:
    /// ─────────────────────────────────────────────────────────────────────
    /// Deposit: $1,000 at 8% APR for 30 days
    ///
    /// Interest = $1,000 × 8% × (30/365) = $6.58
    /// User receives: $1,000 + $6.58 = $1,006.58
    ///
    /// - Principal comes from this contract
    /// - Interest comes from VaultManager (admin-funded liquidity pool)
    /// ─────────────────────────────────────────────────────────────────────
    function withdrawAtMaturity(uint256 depositId) 
        external 
        returns (uint256 principalAmount, uint256 interestAmount) 
    {
        DataTypes.Deposit storage deposit = _deposits[depositId];
        
        // Validate deposit exists and caller owns it
        if (deposit.depositId == 0) {
            revert Errors.DepositDoesNotExist(depositId);
        }
        
        address nftOwner = ownerOf(depositId);
        if (nftOwner != msg.sender) {
            revert Errors.CallerIsNotDepositOwner(msg.sender, nftOwner);
        }
        
        if (deposit.status != DataTypes.DepositStatus.Active) {
            revert Errors.DepositIsNotActive(depositId, uint8(deposit.status));
        }
        
        // Check maturity (calculate on-the-fly, not stored)
        uint256 maturityTimestamp = calculateMaturityTimestamp(depositId);
        if (block.timestamp < maturityTimestamp) {
            revert Errors.DepositNotYetMatured(block.timestamp, maturityTimestamp);
        }

        // Get principal
        principalAmount = deposit.principalAmount;
        
        // Calculate interest using SNAPSHOT rate (protected from plan changes)
        DataTypes.Plan memory plan = _savingPlans[deposit.planId];
        uint256 termDurationInSeconds = uint256(plan.termLengthInDays) * 1 days;
        
        interestAmount = InterestCalculator.calculateSimpleInterest(
            principalAmount,
            deposit.annualRateSnapshot,
            termDurationInSeconds
        );

        // Update status BEFORE external calls (reentrancy protection pattern)
        deposit.status = DataTypes.DepositStatus.WithdrawnAtMaturity;

        // Transfer interest from vault to user
        vaultManager.payoutInterest(msg.sender, interestAmount);

        // Transfer principal from this contract to user
        _depositToken.safeTransfer(msg.sender, principalAmount);

        emit Withdrawn(depositId, msg.sender, principalAmount, interestAmount, false);
    }

    /// @inheritdoc IWithdrawalHandler
    /// @dev Early withdrawal: user gets principal minus penalty, NO interest
    ///
    /// MATH EXAMPLE:
    /// ─────────────────────────────────────────────────────────────────────
    /// Deposit: $1,000 with 5% penalty
    /// User withdraws after 10 days (before maturity)
    ///
    /// Penalty = $1,000 × 5% = $50
    /// User receives: $1,000 - $50 = $950
    /// Interest forfeited: $0 (you break the term, you lose interest)
    ///
    /// Penalty goes to feeReceiver (via VaultManager.distributePenalty)
    /// ─────────────────────────────────────────────────────────────────────
    function withdrawEarly(uint256 depositId) 
        external 
        returns (uint256 amountAfterPenalty, uint256 penaltyAmount) 
    {
        DataTypes.Deposit storage deposit = _deposits[depositId];
        
        // Validate deposit exists and caller owns it
        if (deposit.depositId == 0) {
            revert Errors.DepositDoesNotExist(depositId);
        }
        
        address nftOwner = ownerOf(depositId);
        if (nftOwner != msg.sender) {
            revert Errors.CallerIsNotDepositOwner(msg.sender, nftOwner);
        }
        
        if (deposit.status != DataTypes.DepositStatus.Active) {
            revert Errors.DepositIsNotActive(depositId, uint8(deposit.status));
        }

        uint256 principalAmount = deposit.principalAmount;
        
        // Calculate penalty using SNAPSHOT rate
        (penaltyAmount, amountAfterPenalty) = PenaltyCalculator.calculateEarlyWithdrawalPenalty(
            principalAmount,
            deposit.penaltyRateSnapshot
        );

        // Update status BEFORE external calls
        deposit.status = DataTypes.DepositStatus.WithdrawnEarly;

        // Send penalty to vault for distribution to feeReceiver
        _depositToken.safeTransfer(address(vaultManager), penaltyAmount);
        vaultManager.distributePenalty(penaltyAmount);

        // Send remaining amount to user
        _depositToken.safeTransfer(msg.sender, amountAfterPenalty);

        emit Withdrawn(depositId, msg.sender, principalAmount, 0, true);
    }

    // ═══════════════════════════════════════════════════════════════════════
    // RENEWALS (IRenewalHandler)
    // ═══════════════════════════════════════════════════════════════════════

    /// @inheritdoc IRenewalHandler
    /// @dev Manual renewal: owner renews into any enabled plan
    ///      Interest is COMPOUNDED (added to new principal)
    ///
    /// COMPOUND INTEREST EXAMPLE:
    /// ─────────────────────────────────────────────────────────────────────
    /// Round 1: Deposit $1,000 at 8% for 30 days → earn $6.58
    /// Renew:   New deposit = $1,000 + $6.58 = $1,006.58
    /// Round 2: $1,006.58 at 8% for 30 days → earn $6.62
    ///
    /// After 2 rounds: $1,013.20 (vs $1,013.16 with simple interest)
    /// The difference grows larger with each renewal!
    /// ─────────────────────────────────────────────────────────────────────
    function renewDepositIntoNewPlan(
        uint256 depositId, 
        uint256 newPlanId
    ) external returns (uint256 newDepositId) {
        DataTypes.Deposit storage oldDeposit = _deposits[depositId];
        
        // Validate old deposit
        if (oldDeposit.depositId == 0) {
            revert Errors.DepositDoesNotExist(depositId);
        }
        
        address nftOwner = ownerOf(depositId);
        if (nftOwner != msg.sender) {
            revert Errors.CallerIsNotDepositOwner(msg.sender, nftOwner);
        }
        
        if (oldDeposit.status != DataTypes.DepositStatus.Active) {
            revert Errors.DepositIsNotActive(depositId, uint8(oldDeposit.status));
        }
        
        // Check maturity
        uint256 maturityTimestamp = calculateMaturityTimestamp(depositId);
        if (block.timestamp < maturityTimestamp) {
            revert Errors.DepositNotYetMatured(block.timestamp, maturityTimestamp);
        }

        // Validate new plan
        DataTypes.Plan memory oldPlan = _savingPlans[oldDeposit.planId];
        DataTypes.Plan memory newPlan = _savingPlans[newPlanId];
        
        if (newPlan.planId == 0) {
            revert Errors.PlanDoesNotExist(newPlanId);
        }
        if (!newPlan.isEnabled) {
            revert Errors.PlanIsNotEnabled(newPlanId);
        }

        // Calculate interest from old deposit
        uint256 termDurationInSeconds = uint256(oldPlan.termLengthInDays) * 1 days;
        uint256 interestEarned = InterestCalculator.calculateSimpleInterest(
            oldDeposit.principalAmount,
            oldDeposit.annualRateSnapshot,
            termDurationInSeconds
        );

        // Get interest from vault (for compounding)
        vaultManager.payoutInterest(address(this), interestEarned);

        // New principal = old principal + interest (compound!)
        uint256 newPrincipalAmount = oldDeposit.principalAmount + interestEarned;

        // Validate against new plan's constraints
        if (newPlan.minimumDepositAmount > 0 && newPrincipalAmount < newPlan.minimumDepositAmount) {
            revert Errors.DepositAmountBelowMinimum(newPrincipalAmount, newPlan.minimumDepositAmount);
        }
        if (newPlan.maximumDepositAmount > 0 && newPrincipalAmount > newPlan.maximumDepositAmount) {
            revert Errors.DepositAmountAboveMaximum(newPrincipalAmount, newPlan.maximumDepositAmount);
        }

        // Update old deposit status
        oldDeposit.status = DataTypes.DepositStatus.RenewedManually;

        // Create new deposit
        newDepositId = _nextDepositId++;
        
        _deposits[newDepositId] = DataTypes.Deposit({
            depositId: uint64(newDepositId),
            planId: uint32(newPlanId),
            annualRateSnapshot: newPlan.annualRateBasisPoints,
            penaltyRateSnapshot: newPlan.earlyPenaltyBasisPoints,
            status: DataTypes.DepositStatus.Active,
            depositor: msg.sender,
            principalAmount: newPrincipalAmount,
            openedAtTimestamp: block.timestamp
        });

        // Mint new NFT
        _safeMint(msg.sender, newDepositId);

        emit Renewed(depositId, newDepositId, newPrincipalAmount, newPlanId);
    }

    /// @inheritdoc IRenewalHandler
    /// @dev Auto-renewal: triggered by ANYONE after grace period
    ///      Uses SAME plan with ORIGINAL snapshot APR (user protection!)
    ///
    /// WHY ANYONE CAN CALL?
    /// ─────────────────────────────────────────────────────────────────────
    /// If only owner could call, they might forget and funds sit idle.
    /// Allowing anyone to trigger auto-renewal:
    /// - Protects user from missing renewal window
    /// - Bot/keeper services can automate this
    /// - Original APR is kept, so no exploitation possible
    ///
    /// SNAPSHOT PROTECTION:
    /// Even if admin raised APR from 8% to 5%, your auto-renewed
    /// deposit keeps the original 8%! Fair for early users.
    /// ─────────────────────────────────────────────────────────────────────
    function triggerAutoRenewal(uint256 depositId) 
        external 
        returns (uint256 newDepositId) 
    {
        DataTypes.Deposit storage oldDeposit = _deposits[depositId];
        
        // Validate old deposit
        if (oldDeposit.depositId == 0) {
            revert Errors.DepositDoesNotExist(depositId);
        }
        
        if (oldDeposit.status != DataTypes.DepositStatus.Active) {
            revert Errors.DepositIsNotActive(depositId, uint8(oldDeposit.status));
        }
        
        // Check grace period has passed
        uint256 maturityTimestamp = calculateMaturityTimestamp(depositId);
        uint256 gracePeriodEndsAt = maturityTimestamp + autoRenewalGracePeriod;
        
        if (block.timestamp < gracePeriodEndsAt) {
            revert Errors.DepositStillInGracePeriod(block.timestamp, gracePeriodEndsAt);
        }

        // Get original owner (for minting new NFT)
        address originalOwner = ownerOf(depositId);
        DataTypes.Plan memory plan = _savingPlans[oldDeposit.planId];

        // Calculate interest from old deposit using ORIGINAL snapshot APR
        uint256 termDurationInSeconds = uint256(plan.termLengthInDays) * 1 days;
        uint256 interestEarned = InterestCalculator.calculateSimpleInterest(
            oldDeposit.principalAmount,
            oldDeposit.annualRateSnapshot,  // SNAPSHOT, not current plan rate!
            termDurationInSeconds
        );

        // Get interest from vault
        vaultManager.payoutInterest(address(this), interestEarned);

        // New principal = old principal + interest
        uint256 newPrincipalAmount = oldDeposit.principalAmount + interestEarned;

        // Update old deposit status
        oldDeposit.status = DataTypes.DepositStatus.RenewedAutomatically;

        // Create new deposit with SAME plan and ORIGINAL snapshot rates
        newDepositId = _nextDepositId++;
        
        _deposits[newDepositId] = DataTypes.Deposit({
            depositId: uint64(newDepositId),
            planId: oldDeposit.planId,  // Same plan
            annualRateSnapshot: oldDeposit.annualRateSnapshot,      // Keep original APR!
            penaltyRateSnapshot: oldDeposit.penaltyRateSnapshot,    // Keep original penalty!
            status: DataTypes.DepositStatus.Active,
            depositor: originalOwner,
            principalAmount: newPrincipalAmount,
            openedAtTimestamp: block.timestamp
        });

        // Mint new NFT to original owner
        _safeMint(originalOwner, newDepositId);

        emit Renewed(depositId, newDepositId, newPrincipalAmount, oldDeposit.planId);
    }

    // ═══════════════════════════════════════════════════════════════════════
    // ADMIN FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice Update the vault manager address
    /// @param newVaultManager The new VaultManager contract
    function setVaultManager(address newVaultManager) external onlyOwner {
        if (newVaultManager == address(0)) {
            revert Errors.ZeroAddressNotAllowed("newVaultManager");
        }
        vaultManager = IVaultManager(newVaultManager);
    }

    /// @notice Update the grace period for auto-renewal
    /// @param newGracePeriod New grace period in seconds
    function setAutoRenewalGracePeriod(uint256 newGracePeriod) external onlyOwner {
        autoRenewalGracePeriod = newGracePeriod;
    }

    // ═══════════════════════════════════════════════════════════════════════
    // VIEW FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice Get the deposit token address
    /// @return The ERC20 token used for deposits
    function token() external view returns (address) {
        return address(_depositToken);
    }

    /// @notice Get the vault manager address
    /// @return The VaultManager contract address
    function vault() external view returns (address) {
        return address(vaultManager);
    }
    
    /// @notice Get the grace period for auto-renewal
    /// @return Grace period in seconds
    function gracePeriod() external view returns (uint256) {
        return autoRenewalGracePeriod;
    }
}
