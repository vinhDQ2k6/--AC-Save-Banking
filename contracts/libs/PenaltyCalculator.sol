// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title PenaltyCalculator
/// @notice Calculates early withdrawal penalties for term deposits
/// @dev Simple percentage calculation using basis points
///
/// ╔═══════════════════════════════════════════════════════════════════════════╗
/// ║                  FEYNMAN EXPLANATION: EARLY WITHDRAWAL                    ║
/// ╠═══════════════════════════════════════════════════════════════════════════╣
/// ║                                                                           ║
/// ║  When you open a term deposit, you're promising to keep money locked     ║
/// ║  for a certain period. If you break that promise (withdraw early),       ║
/// ║  you pay a penalty as compensation to the bank.                          ║
/// ║                                                                           ║
/// ║  REAL WORLD EXAMPLE:                                                     ║
/// ║  ─────────────────────────────────────────────────────────────────────   ║
/// ║  You deposit $1,000 with a 5% early withdrawal penalty.                  ║
/// ║  After 10 days, you need the money urgently.                             ║
/// ║                                                                           ║
/// ║  What happens:                                                            ║
/// ║  - Penalty = $1,000 × 5% = $50                                           ║
/// ║  - You receive = $1,000 - $50 = $950                                     ║
/// ║  - Penalty goes to fee receiver (bank's revenue)                         ║
/// ║  - You get NO interest (forfeited for breaking the term)                 ║
/// ║                                                                           ║
/// ╠═══════════════════════════════════════════════════════════════════════════╣
/// ║                         WHY THIS DESIGN?                                  ║
/// ╠═══════════════════════════════════════════════════════════════════════════╣
/// ║                                                                           ║
/// ║  1. PROPORTIONAL PENALTY: Fixed % means bigger deposits pay more,        ║
/// ║     which is fair.                                                        ║
/// ║                                                                           ║
/// ║  2. NO INTEREST ON EARLY: Simpler than calculating partial interest.     ║
/// ║     Also discourages gaming the system.                                  ║
/// ║                                                                           ║
/// ║  3. SNAPSHOT PROTECTION: Penalty rate is captured when deposit opens.    ║
/// ║     Admin can't change it afterwards for existing deposits.              ║
/// ║                                                                           ║
/// ╚═══════════════════════════════════════════════════════════════════════════╝

library PenaltyCalculator {
    // ═══════════════════════════════════════════════════════════════════════
    // CONSTANTS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Basis points denominator (10,000 = 100%)
    /// @dev Same as InterestCalculator for consistency
    uint256 internal constant BASIS_POINTS_DENOMINATOR = 10_000;

    // ═══════════════════════════════════════════════════════════════════════
    // PENALTY CALCULATION
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Calculates early withdrawal penalty
    /// @dev Penalty = Principal × PenaltyRate / 10000
    ///
    /// @param principalAmount The original deposit amount
    ///        Example: 1,000,000,000 = 1,000 USDC (6 decimals)
    ///
    /// @param penaltyBasisPoints The penalty rate in basis points
    ///        Example: 500 = 5%, 1000 = 10%
    ///
    /// @return penaltyAmount How much is deducted as penalty
    /// @return amountAfterPenalty What the user actually receives
    ///
    /// @custom:example
    ///   Input:  principal=1,000,000,000 (1000 USDC), penalty=500 (5%)
    ///   Math:   penalty = 1,000,000,000 × 500 / 10,000 = 50,000,000
    ///          afterPenalty = 1,000,000,000 - 50,000,000 = 950,000,000
    ///   Output: penaltyAmount=50,000,000 (~50 USDC)
    ///          amountAfterPenalty=950,000,000 (~950 USDC)
    function calculateEarlyWithdrawalPenalty(
        uint256 principalAmount,
        uint16 penaltyBasisPoints
    ) internal pure returns (uint256 penaltyAmount, uint256 amountAfterPenalty) {
        // If penalty rate is 0, no penalty (some plans might allow free early withdrawal)
        if (penaltyBasisPoints == 0) {
            return (0, principalAmount);
        }
        
        // Calculate penalty: principal × rate / 10000
        // Multiply first, then divide (preserves precision)
        penaltyAmount = (principalAmount * uint256(penaltyBasisPoints)) / BASIS_POINTS_DENOMINATOR;
        
        // What user receives = principal - penalty
        // This is safe because penalty is always <= principal (rate <= 10000)
        amountAfterPenalty = principalAmount - penaltyAmount;
    }
}
