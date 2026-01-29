// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title InterestCalculator
/// @notice Calculates interest for term deposits using simple interest formula
/// @dev All calculations use integer arithmetic with basis points (1 bp = 0.01%)
///
/// ╔═══════════════════════════════════════════════════════════════════════════╗
/// ║                    FEYNMAN EXPLANATION: SIMPLE INTEREST                   ║
/// ╠═══════════════════════════════════════════════════════════════════════════╣
/// ║                                                                           ║
/// ║  "Simple interest" means you earn interest only on your original money,  ║
/// ║   NOT on interest you've already earned (that would be "compound").      ║
/// ║                                                                           ║
/// ║   Formula: Interest = Principal × Rate × Time                            ║
/// ║                                                                           ║
/// ║   REAL WORLD EXAMPLE:                                                    ║
/// ║   ─────────────────────────────────────────────────────────────────────  ║
/// ║   You deposit $1,000 at 8% APR for 30 days.                              ║
/// ║                                                                           ║
/// ║   Step 1: How much interest in a FULL year?                              ║
/// ║           $1,000 × 8% = $80 per year                                     ║
/// ║                                                                           ║
/// ║   Step 2: How much for just 30 days?                                     ║
/// ║           $80 × (30 ÷ 365) = $80 × 0.0822 = $6.58                        ║
/// ║                                                                           ║
/// ║   So you earn about $6.58 after 30 days!                                 ║
/// ║                                                                           ║
/// ╠═══════════════════════════════════════════════════════════════════════════╣
/// ║                         IN CODE (BASIS POINTS)                            ║
/// ╠═══════════════════════════════════════════════════════════════════════════╣
/// ║                                                                           ║
/// ║   We use "basis points" instead of percentages for precision:            ║
/// ║   - 1 basis point = 0.01%                                                ║
/// ║   - 100 basis points = 1%                                                ║
/// ║   - 800 basis points = 8%                                                ║
/// ║   - 10,000 basis points = 100%                                           ║
/// ║                                                                           ║
/// ║   Why? Percentages like 8.25% would need decimals.                       ║
/// ║   With basis points: 8.25% = 825 bps (a nice integer!)                   ║
/// ║                                                                           ║
/// ║   Formula in code:                                                        ║
/// ║   interest = (principal × rateBps × seconds) ÷ (365 days × 10000)        ║
/// ║                                                                           ║
/// ╠═══════════════════════════════════════════════════════════════════════════╣
/// ║                    ⚠️  IMPORTANT: PRECISION ORDER!  ⚠️                   ║
/// ╠═══════════════════════════════════════════════════════════════════════════╣
/// ║                                                                           ║
/// ║   In integer math, order of operations matters A LOT!                    ║
/// ║                                                                           ║
/// ║   ❌ WRONG: (principal ÷ 10000) × rate                                   ║
/// ║      Example: (1000 ÷ 10000) × 800 = 0 × 800 = 0 (lost all precision!)   ║
/// ║                                                                           ║
/// ║   ✅ RIGHT: (principal × rate) ÷ 10000                                   ║
/// ║      Example: (1000 × 800) ÷ 10000 = 800000 ÷ 10000 = 80                 ║
/// ║                                                                           ║
/// ║   ALWAYS multiply first, then divide!                                    ║
/// ║                                                                           ║
/// ╚═══════════════════════════════════════════════════════════════════════════╝

library InterestCalculator {
    // ═══════════════════════════════════════════════════════════════════════
    // CONSTANTS
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Seconds in a standard year (365 days)
    /// @dev Using 365 days (not 365.25) for simplicity. Most banks do this too.
    uint256 internal constant SECONDS_PER_YEAR = 365 days; // = 31,536,000 seconds
    
    /// @notice Basis points denominator (10,000 = 100%)
    /// @dev 100 bps = 1%, 800 bps = 8%, 10000 bps = 100%
    uint256 internal constant BASIS_POINTS_DENOMINATOR = 10_000;

    // ═══════════════════════════════════════════════════════════════════════
    // INTEREST CALCULATION
    // ═══════════════════════════════════════════════════════════════════════
    
    /// @notice Calculates simple interest for a term deposit
    /// @dev Interest = Principal × Rate × Time / (Year × BasisPointsDenominator)
    ///
    /// @param principalAmount The deposited amount
    ///        Example: 1,000,000,000 = 1,000 USDC (with 6 decimals)
    ///
    /// @param annualRateBasisPoints The yearly interest rate in basis points
    ///        Example: 800 = 8% APR, 1250 = 12.5% APR
    ///
    /// @param termDurationInSeconds How long the deposit is locked
    ///        Example: 2,592,000 = 30 days (30 × 24 × 60 × 60)
    ///
    /// @return interestEarned The interest amount in same decimals as principal
    ///
    /// @custom:example
    ///   Input:  principal=1,000,000,000 (1000 USDC), rate=800 (8%), time=2,592,000 (30 days)
    ///   Math:   (1,000,000,000 × 800 × 2,592,000) / (31,536,000 × 10,000)
    ///         = 2,073,600,000,000,000,000 / 315,360,000,000
    ///         = 6,575,342
    ///   Output: 6,575,342 = ~6.58 USDC
    function calculateSimpleInterest(
        uint256 principalAmount,
        uint16 annualRateBasisPoints,
        uint256 termDurationInSeconds
    ) internal pure returns (uint256 interestEarned) {
        // Early return for zero inputs (saves gas and prevents division by zero issues)
        if (principalAmount == 0 || annualRateBasisPoints == 0 || termDurationInSeconds == 0) {
            return 0;
        }
        
        // STEP 1: Multiply first (preserves precision)
        // This can be a very large number, but Solidity's uint256 can handle it
        // Max safe: ~10^18 (token amount) × 10^4 (bps) × 10^8 (seconds) = ~10^30 < 10^77 (uint256 max)
        uint256 numerator = principalAmount * uint256(annualRateBasisPoints) * termDurationInSeconds;
        
        // STEP 2: Then divide by (year × basis points)
        uint256 denominator = SECONDS_PER_YEAR * BASIS_POINTS_DENOMINATOR;
        
        // STEP 3: Integer division (rounds down - user gets slightly less, which is safer)
        interestEarned = numerator / denominator;
    }
}
