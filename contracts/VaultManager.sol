// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";

import {IVaultManager} from "./interfaces/IVaultManager.sol";
import {Errors} from "./types/Errors.sol";

/// @title VaultManager
/// @author AC Capstone Project
/// @notice Manages the liquidity pool for interest payouts and fee collection
/// @dev Separate contract for vault operations (Single Responsibility Principle)
///
/// ╔═══════════════════════════════════════════════════════════════════════════╗
/// ║                    FEYNMAN EXPLANATION: VAULT MANAGER                     ║
/// ╠═══════════════════════════════════════════════════════════════════════════╣
/// ║                                                                           ║
/// ║  Think of VaultManager as the bank's "treasury department":              ║
/// ║                                                                           ║
/// ║  1. FUNDING (Admin role)                                                 ║
/// ║     └── Admin deposits tokens to pay future interest                     ║
/// ║     └── Like a bank setting aside reserves for customer interest         ║
/// ║                                                                           ║
/// ║  2. INTEREST PAYOUTS (Called by SavingCore)                              ║
/// ║     └── When user withdraws at maturity, SavingCore calls us             ║
/// ║     └── We send the interest from our pool to the user                   ║
/// ║                                                                           ║
/// ║  3. PENALTY COLLECTION (Called by SavingCore)                            ║
/// ║     └── When user withdraws early, penalty is sent here                  ║
/// ║     └── We forward it to feeReceiver (bank's revenue account)            ║
/// ║                                                                           ║
/// ║  4. PAUSE CONTROL (Emergency brake)                                      ║
/// ║     └── Admin can pause all payouts in case of emergency                 ║
/// ║     └── Like a bank freeze during a security incident                    ║
/// ║                                                                           ║
/// ╚═══════════════════════════════════════════════════════════════════════════╝

contract VaultManager is IVaultManager, Ownable, Pausable {
    using SafeERC20 for IERC20;

    // ═══════════════════════════════════════════════════════════════════════
    // STATE VARIABLES
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice The stablecoin token managed by this vault
    /// @dev Must match SavingCore's token for the system to work
    IERC20 private immutable _vaultToken;
    
    /// @notice Address that receives early withdrawal penalties
    /// @dev Could be a treasury, multisig, or burn address
    address public feeReceiver;
    
    /// @notice The SavingCore contract authorized to call payout functions
    /// @dev Only this address can call payoutInterest and distributePenalty
    address public savingCore;
    
    /// @notice Total balance of tokens in the vault
    /// @dev Tracked manually for gas efficiency (cheaper than balanceOf calls)
    uint256 public totalBalance;

    // ═══════════════════════════════════════════════════════════════════════
    // EVENTS - Inherited from IVaultManager
    // ═══════════════════════════════════════════════════════════════════════
    // VaultFunded, VaultWithdrawn, FeeReceiverUpdated are defined in interface

    // ═══════════════════════════════════════════════════════════════════════
    // MODIFIERS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Restricts function to SavingCore contract only
    /// @dev Critical for security - only SavingCore can trigger payouts
    modifier onlySavingCore() {
        if (msg.sender != savingCore) {
            revert Errors.CallerIsNotSavingCore(msg.sender, savingCore);
        }
        _;
    }

    // ═══════════════════════════════════════════════════════════════════════
    // CONSTRUCTOR
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Initialize the VaultManager
    /// @param tokenAddress The stablecoin token (must match SavingCore)
    /// @param initialFeeReceiver Address to receive early withdrawal penalties
    /// @param initialOwner Who will own this contract (has admin rights)
    constructor(
        address tokenAddress, 
        address initialFeeReceiver, 
        address initialOwner
    ) Ownable(initialOwner) {
        if (tokenAddress == address(0)) {
            revert Errors.ZeroAddressNotAllowed("tokenAddress");
        }
        if (initialFeeReceiver == address(0)) {
            revert Errors.ZeroAddressNotAllowed("initialFeeReceiver");
        }
        
        _vaultToken = IERC20(tokenAddress);
        feeReceiver = initialFeeReceiver;
    }

    // ═══════════════════════════════════════════════════════════════════════
    // ADMIN FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════════

    /// @inheritdoc IVaultManager
    /// @dev Admin adds tokens to the vault for interest payouts
    ///
    /// WHY FUND THE VAULT?
    /// ─────────────────────────────────────────────────────────────────────
    /// When users withdraw at maturity, they receive interest.
    /// That interest must come from somewhere - this vault!
    ///
    /// Admin's job:
    /// 1. Calculate expected interest payouts (sum of all active deposits)
    /// 2. Fund vault with enough tokens to cover payouts + buffer
    /// 3. Monitor and top up as needed
    ///
    /// If vault runs dry, withdrawals will fail! (VaultInsufficientLiquidity)
    /// ─────────────────────────────────────────────────────────────────────
    function fundVault(uint256 amount) external onlyOwner {
        if (amount == 0) {
            revert Errors.AmountMustBeGreaterThanZero();
        }

        // Transfer tokens from admin to vault
        _vaultToken.safeTransferFrom(msg.sender, address(this), amount);
        
        // Update balance tracker
        totalBalance += amount;

        emit VaultFunded(amount, totalBalance);
    }

    /// @inheritdoc IVaultManager
    /// @dev Admin withdraws excess tokens from vault
    ///
    /// WHEN TO WITHDRAW?
    /// ─────────────────────────────────────────────────────────────────────
    /// - Vault has more than needed (over-funded)
    /// - Economic conditions change (lower APR means less interest to pay)
    /// - Business decision to reallocate funds
    ///
    /// ⚠️ CAREFUL: Don't withdraw so much that payouts fail!
    /// Good practice: Keep buffer of 10-20% above expected payouts
    /// ─────────────────────────────────────────────────────────────────────
    function withdrawVault(uint256 amount) external onlyOwner {
        if (amount > totalBalance) {
            revert Errors.VaultInsufficientLiquidity(amount, totalBalance);
        }

        // Update balance tracker BEFORE transfer (reentrancy protection)
        totalBalance -= amount;
        
        // Transfer tokens to admin
        _vaultToken.safeTransfer(msg.sender, amount);

        emit VaultWithdrawn(amount, totalBalance);
    }

    /// @inheritdoc IVaultManager
    /// @dev Update the address that receives penalties
    function setFeeReceiver(address newFeeReceiver) external onlyOwner {
        if (newFeeReceiver == address(0)) {
            revert Errors.ZeroAddressNotAllowed("newFeeReceiver");
        }
        
        feeReceiver = newFeeReceiver;
        emit FeeReceiverUpdated(newFeeReceiver);
    }

    /// @notice Set the SavingCore contract address
    /// @dev Must be called after deploying SavingCore
    /// @param newSavingCore The SavingCore contract address
    function setSavingCore(address newSavingCore) external onlyOwner {
        if (newSavingCore == address(0)) {
            revert Errors.ZeroAddressNotAllowed("newSavingCore");
        }
        savingCore = newSavingCore;
    }

    /// @inheritdoc IVaultManager
    /// @dev Emergency pause - blocks all payouts
    function pause() external onlyOwner {
        _pause();
    }

    /// @inheritdoc IVaultManager
    /// @dev Resume normal operations
    function unpause() external onlyOwner {
        _unpause();
    }

    // ═══════════════════════════════════════════════════════════════════════
    // SAVINGCORE FUNCTIONS (Restricted access)
    // ═══════════════════════════════════════════════════════════════════════

    /// @inheritdoc IVaultManager
    /// @dev SavingCore calls this when user withdraws at maturity
    ///
    /// FLOW:
    /// ─────────────────────────────────────────────────────────────────────
    /// 1. User calls SavingCore.withdrawAtMaturity()
    /// 2. SavingCore calculates interest
    /// 3. SavingCore calls this function: payoutInterest(user, interest)
    /// 4. We send tokens directly from vault to user
    /// 5. SavingCore sends principal to user (from its own balance)
    /// ─────────────────────────────────────────────────────────────────────
    function payoutInterest(address to, uint256 amount)
        external
        onlySavingCore
        whenNotPaused
    {
        if (amount > totalBalance) {
            revert Errors.VaultInsufficientLiquidity(amount, totalBalance);
        }

        // Update balance tracker BEFORE transfer
        totalBalance -= amount;
        
        // Send interest to recipient
        _vaultToken.safeTransfer(to, amount);
    }

    /// @inheritdoc IVaultManager
    /// @dev SavingCore calls this when user withdraws early
    ///
    /// FLOW:
    /// ─────────────────────────────────────────────────────────────────────
    /// 1. User calls SavingCore.withdrawEarly()
    /// 2. SavingCore calculates penalty
    /// 3. SavingCore transfers penalty tokens TO this vault
    /// 4. SavingCore calls distributePenalty(amount)
    /// 5. We forward the penalty to feeReceiver
    ///
    /// Note: Penalty tokens are already in vault when this is called
    /// ─────────────────────────────────────────────────────────────────────
    function distributePenalty(uint256 amount)
        external
        onlySavingCore
        whenNotPaused
    {
        // Forward penalty to fee receiver
        _vaultToken.safeTransfer(feeReceiver, amount);
    }

    // ═══════════════════════════════════════════════════════════════════════
    // VIEW FUNCTIONS
    // ═══════════════════════════════════════════════════════════════════════

    /// @inheritdoc IVaultManager
    function token() external view returns (address) {
        return address(_vaultToken);
    }

    /// @inheritdoc IVaultManager
    function isPaused() external view returns (bool) {
        return paused();
    }
}
