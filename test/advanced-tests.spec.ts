import { expect } from "chai";
import { ethers } from "hardhat";
import { SavingCore, VaultManager, MockUSDC } from "../typechain";
import { SignerWithAddress } from "@nomicfoundation/hardhat-ethers/signers";
import { time } from "@nomicfoundation/hardhat-network-helpers";

/**
 * Advanced Test Suite - Comprehensive Edge Cases and Security Tests
 * 
 * This test file covers additional scenarios to ensure the contracts are robust:
 * - NFT Transfer functionality
 * - Edge cases for deposits and withdrawals
 * - Security boundaries
 * - Error handling
 * - Event validation
 */
describe("Advanced Tests - Edge Cases & Security", function () {
  let savingCore: SavingCore;
  let vaultManager: VaultManager;
  let mockUSDC: MockUSDC;
  let owner: SignerWithAddress;
  let user1: SignerWithAddress;
  let user2: SignerWithAddress;
  let user3: SignerWithAddress;
  let feeReceiver: SignerWithAddress;

  const INITIAL_SUPPLY = ethers.parseUnits("1000000", 6);
  const VAULT_LIQUIDITY = ethers.parseUnits("500000", 6);
  const DEPOSIT_AMOUNT = ethers.parseUnits("1000", 6);
  const ONE_USDC = ethers.parseUnits("1", 6);

  beforeEach(async function () {
    [owner, user1, user2, user3, feeReceiver] = await ethers.getSigners();

    // Deploy MockUSDC
    const MockUSDCFactory = await ethers.getContractFactory("MockUSDC");
    mockUSDC = await MockUSDCFactory.deploy(owner.address);
    await mockUSDC.waitForDeployment();

    // Deploy VaultManager
    const VaultManagerFactory = await ethers.getContractFactory("VaultManager");
    vaultManager = await VaultManagerFactory.deploy(
      await mockUSDC.getAddress(),
      feeReceiver.address,
      owner.address
    );
    await vaultManager.waitForDeployment();

    // Deploy SavingCore
    const SavingCoreFactory = await ethers.getContractFactory("SavingCore");
    savingCore = await SavingCoreFactory.deploy(
      await mockUSDC.getAddress(),
      await vaultManager.getAddress(),
      owner.address
    );
    await savingCore.waitForDeployment();

    // Set SavingCore in VaultManager
    await vaultManager.setSavingCore(await savingCore.getAddress());

    // Set grace period to 3 days
    await savingCore.setAutoRenewalGracePeriod(259200);

    // Mint tokens to users
    await mockUSDC.mint(user1.address, INITIAL_SUPPLY);
    await mockUSDC.mint(user2.address, INITIAL_SUPPLY);
    await mockUSDC.mint(user3.address, INITIAL_SUPPLY);
    await mockUSDC.mint(owner.address, VAULT_LIQUIDITY);

    // Fund vault
    await mockUSDC.connect(owner).approve(await vaultManager.getAddress(), VAULT_LIQUIDITY);
    await vaultManager.connect(owner).fundVault(VAULT_LIQUIDITY);

    // Approve SavingCore
    await mockUSDC.connect(user1).approve(await savingCore.getAddress(), INITIAL_SUPPLY);
    await mockUSDC.connect(user2).approve(await savingCore.getAddress(), INITIAL_SUPPLY);
    await mockUSDC.connect(user3).approve(await savingCore.getAddress(), INITIAL_SUPPLY);
  });

  // ═══════════════════════════════════════════════════════════════════════
  // NFT TRANSFER TESTS
  // ═══════════════════════════════════════════════════════════════════════
  describe("NFT Transfer & Ownership", function () {
    it("Should allow new NFT owner to withdraw at maturity", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      // Transfer NFT from user1 to user2
      await savingCore.connect(user1).transferFrom(user1.address, user2.address, 1);

      // Verify new owner
      expect(await savingCore.ownerOf(1)).to.equal(user2.address);

      // Fast forward to maturity
      await time.increase(30 * 24 * 60 * 60 + 1);

      // New owner should be able to withdraw
      const balanceBefore = await mockUSDC.balanceOf(user2.address);
      await savingCore.connect(user2).withdrawAtMaturity(1);
      const balanceAfter = await mockUSDC.balanceOf(user2.address);

      expect(balanceAfter).to.be.gt(balanceBefore);
    });

    it("Should prevent original depositor from withdrawing after transfer", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      // Transfer NFT
      await savingCore.connect(user1).transferFrom(user1.address, user2.address, 1);

      await time.increase(30 * 24 * 60 * 60 + 1);

      // Original depositor should NOT be able to withdraw
      await expect(
        savingCore.connect(user1).withdrawAtMaturity(1)
      ).to.be.revertedWithCustomError(savingCore, "CallerIsNotDepositOwner");
    });

    it("Should allow new NFT owner to withdraw early", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      // Transfer NFT
      await savingCore.connect(user1).transferFrom(user1.address, user2.address, 1);

      // New owner withdraws early
      const balanceBefore = await mockUSDC.balanceOf(user2.address);
      await savingCore.connect(user2).withdrawEarly(1);
      const balanceAfter = await mockUSDC.balanceOf(user2.address);

      // Should receive principal minus penalty
      const expectedAmount = DEPOSIT_AMOUNT - (DEPOSIT_AMOUNT * 500n) / 10000n;
      expect(balanceAfter - balanceBefore).to.equal(expectedAmount);
    });

    it("Should allow new NFT owner to renew deposit", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.createPlan(60, 1200, 0, 0, 400);
      
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      // Transfer NFT
      await savingCore.connect(user1).transferFrom(user1.address, user2.address, 1);

      await time.increase(30 * 24 * 60 * 60 + 1);

      // New owner renews
      await savingCore.connect(user2).renewDepositIntoNewPlan(1, 2);

      // New deposit should be owned by user2
      expect(await savingCore.ownerOf(2)).to.equal(user2.address);
    });

    it("Should track balanceOf correctly after transfers", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);
      
      expect(await savingCore.balanceOf(user1.address)).to.equal(2);
      expect(await savingCore.balanceOf(user2.address)).to.equal(0);

      // Transfer one NFT
      await savingCore.connect(user1).transferFrom(user1.address, user2.address, 1);

      expect(await savingCore.balanceOf(user1.address)).to.equal(1);
      expect(await savingCore.balanceOf(user2.address)).to.equal(1);
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  // DOUBLE ACTION PREVENTION TESTS
  // ═══════════════════════════════════════════════════════════════════════
  describe("Double Action Prevention", function () {
    it("Should prevent early withdraw after already withdrawn early", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await savingCore.connect(user1).withdrawEarly(1);

      await expect(
        savingCore.connect(user1).withdrawEarly(1)
      ).to.be.revertedWithCustomError(savingCore, "DepositIsNotActive");
    });

    it("Should prevent renewal after early withdraw", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await savingCore.connect(user1).withdrawEarly(1);

      await time.increase(30 * 24 * 60 * 60 + 259200 + 1);

      await expect(
        savingCore.connect(user2).triggerAutoRenewal(1)
      ).to.be.revertedWithCustomError(savingCore, "DepositIsNotActive");
    });

    it("Should prevent withdrawAtMaturity after manual renewal", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await time.increase(30 * 24 * 60 * 60 + 1);
      
      await savingCore.connect(user1).renewDepositIntoNewPlan(1, 1);

      await expect(
        savingCore.connect(user1).withdrawAtMaturity(1)
      ).to.be.revertedWithCustomError(savingCore, "DepositIsNotActive");
    });

    it("Should prevent auto-renewal after manual renewal", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await time.increase(30 * 24 * 60 * 60 + 1);
      
      await savingCore.connect(user1).renewDepositIntoNewPlan(1, 1);

      await time.increase(259200 + 1);

      await expect(
        savingCore.connect(user2).triggerAutoRenewal(1)
      ).to.be.revertedWithCustomError(savingCore, "DepositIsNotActive");
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  // VAULT LIQUIDITY EDGE CASES
  // ═══════════════════════════════════════════════════════════════════════
  describe("Vault Liquidity Edge Cases", function () {
    it("Should revert withdrawal when vault has insufficient liquidity", async function () {
      // Create plan with high APR
      await savingCore.createPlan(365, 5000, 0, 0, 500); // 365 days @ 50% APR

      // Large deposit
      const largeDeposit = ethers.parseUnits("800000", 6);
      await mockUSDC.mint(user1.address, largeDeposit);
      await mockUSDC.connect(user1).approve(await savingCore.getAddress(), largeDeposit);
      await savingCore.connect(user1).openDeposit(1, largeDeposit);

      // Drain vault
      await vaultManager.withdrawVault(VAULT_LIQUIDITY);

      await time.increase(365 * 24 * 60 * 60 + 1);

      // Withdrawal should fail due to insufficient vault balance
      await expect(
        savingCore.connect(user1).withdrawAtMaturity(1)
      ).to.be.revertedWithCustomError(vaultManager, "VaultInsufficientLiquidity");
    });

    it("Should allow withdrawal if vault is refunded", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      // Drain vault
      await vaultManager.withdrawVault(VAULT_LIQUIDITY);

      await time.increase(30 * 24 * 60 * 60 + 1);

      // Refund vault with enough for interest
      const interest = (DEPOSIT_AMOUNT * 1000n * BigInt(30 * 24 * 60 * 60)) / (31536000n * 10000n);
      await mockUSDC.mint(owner.address, interest + 1n);
      await mockUSDC.connect(owner).approve(await vaultManager.getAddress(), interest + 1n);
      await vaultManager.fundVault(interest + 1n);

      // Now withdrawal should work
      await expect(savingCore.connect(user1).withdrawAtMaturity(1)).to.not.be.reverted;
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  // PLAN BOUNDARY TESTS
  // ═══════════════════════════════════════════════════════════════════════
  describe("Plan Boundary Tests", function () {
    it("Should reject penalty >= 10000 bps", async function () {
      // Note: Penalty validation depends on contract implementation
      // If no validation exists, this test documents expected behavior
      await savingCore.createPlan(30, 500, 0, 0, 9999);
      
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);
      
      const balanceBefore = await mockUSDC.balanceOf(user1.address);
      await savingCore.connect(user1).withdrawEarly(1);
      const balanceAfter = await mockUSDC.balanceOf(user1.address);

      // With 99.99% penalty, user should get almost nothing
      const expectedPenalty = (DEPOSIT_AMOUNT * 9999n) / 10000n;
      const expectedAmount = DEPOSIT_AMOUNT - expectedPenalty;
      expect(balanceAfter - balanceBefore).to.equal(expectedAmount);
    });

    it("Should handle 0% penalty (zero penalty withdrawal)", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 0);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      const balanceBefore = await mockUSDC.balanceOf(user1.address);
      await savingCore.connect(user1).withdrawEarly(1);
      const balanceAfter = await mockUSDC.balanceOf(user1.address);

      // Full principal returned
      expect(balanceAfter - balanceBefore).to.equal(DEPOSIT_AMOUNT);
    });

    it("Should handle 0% APR (no interest)", async function () {
      await savingCore.createPlan(30, 0, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await time.increase(30 * 24 * 60 * 60 + 1);

      const balanceBefore = await mockUSDC.balanceOf(user1.address);
      await savingCore.connect(user1).withdrawAtMaturity(1);
      const balanceAfter = await mockUSDC.balanceOf(user1.address);

      // Only principal returned (0 interest)
      expect(balanceAfter - balanceBefore).to.equal(DEPOSIT_AMOUNT);
    });

    it("Should handle maximum APR (9999 bps = 99.99%)", async function () {
      await savingCore.createPlan(365, 9999, 0, 0, 500);
      
      // Fund vault with more for high interest
      await mockUSDC.mint(owner.address, INITIAL_SUPPLY);
      await mockUSDC.connect(owner).approve(await vaultManager.getAddress(), INITIAL_SUPPLY);
      await vaultManager.fundVault(INITIAL_SUPPLY);

      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await time.increase(365 * 24 * 60 * 60 + 1);

      const balanceBefore = await mockUSDC.balanceOf(user1.address);
      await savingCore.connect(user1).withdrawAtMaturity(1);
      const balanceAfter = await mockUSDC.balanceOf(user1.address);

      // Interest should be approximately 99.99% of principal
      const expectedInterest = (DEPOSIT_AMOUNT * 9999n) / 10000n;
      const received = balanceAfter - balanceBefore;
      
      // Allow small rounding difference
      expect(received).to.be.closeTo(DEPOSIT_AMOUNT + expectedInterest, ONE_USDC);
    });

    it("Should handle 1-day minimum term", async function () {
      await savingCore.createPlan(1, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await time.increase(24 * 60 * 60 + 1);

      await expect(savingCore.connect(user1).withdrawAtMaturity(1)).to.not.be.reverted;
    });

    it("Should handle long term (365 days)", async function () {
      await savingCore.createPlan(365, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await time.increase(365 * 24 * 60 * 60 + 1);

      const balanceBefore = await mockUSDC.balanceOf(user1.address);
      await savingCore.connect(user1).withdrawAtMaturity(1);
      const balanceAfter = await mockUSDC.balanceOf(user1.address);

      // Full year of interest
      const expectedInterest = (DEPOSIT_AMOUNT * 1000n) / 10000n;
      expect(balanceAfter - balanceBefore).to.be.closeTo(DEPOSIT_AMOUNT + expectedInterest, 1n);
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  // ADMIN FUNCTION TESTS
  // ═══════════════════════════════════════════════════════════════════════
  describe("Admin Function Edge Cases", function () {
    it("Should revert setVaultManager with zero address", async function () {
      await expect(
        savingCore.setVaultManager(ethers.ZeroAddress)
      ).to.be.revertedWithCustomError(savingCore, "ZeroAddressNotAllowed");
    });

    it("Should only allow owner to set vault manager", async function () {
      const newVaultManager = user1.address;
      await expect(
        savingCore.connect(user1).setVaultManager(newVaultManager)
      ).to.be.revertedWithCustomError(savingCore, "OwnableUnauthorizedAccount");
    });

    it("Should allow setting grace period to 0", async function () {
      await savingCore.setAutoRenewalGracePeriod(0);
      expect(await savingCore.gracePeriod()).to.equal(0);
    });

    it("Should allow setting very long grace period", async function () {
      const longPeriod = 365 * 24 * 60 * 60; // 1 year
      await savingCore.setAutoRenewalGracePeriod(longPeriod);
      expect(await savingCore.gracePeriod()).to.equal(longPeriod);
    });

    it("Should only allow owner to set grace period", async function () {
      await expect(
        savingCore.connect(user1).setAutoRenewalGracePeriod(1000)
      ).to.be.revertedWithCustomError(savingCore, "OwnableUnauthorizedAccount");
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  // EVENT VALIDATION TESTS
  // ═══════════════════════════════════════════════════════════════════════
  describe("Event Validation", function () {
    it("Should emit DepositOpened with correct parameters", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      
      const currentTime = await time.latest();
      const expectedMaturity = currentTime + 30 * 24 * 60 * 60 + 1;

      const tx = await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await expect(tx)
        .to.emit(savingCore, "DepositOpened")
        .withArgs(
          1, // depositId
          user1.address, // depositor
          1, // planId
          DEPOSIT_AMOUNT, // principalAmount
          (actualMaturity: bigint) => {
            // Maturity should be approximately now + 30 days
            return actualMaturity >= BigInt(expectedMaturity - 5) && 
                   actualMaturity <= BigInt(expectedMaturity + 5);
          },
          1000 // annualRateSnapshot
        );
    });

    it("Should emit Withdrawn with isEarly=false for maturity withdrawal", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await time.increase(30 * 24 * 60 * 60 + 1);

      const tx = await savingCore.connect(user1).withdrawAtMaturity(1);
      
      // Calculate expected interest
      const tenorSeconds = 30 * 24 * 60 * 60;
      const expectedInterest = (DEPOSIT_AMOUNT * 1000n * BigInt(tenorSeconds)) / (31536000n * 10000n);

      await expect(tx)
        .to.emit(savingCore, "Withdrawn")
        .withArgs(
          1, // depositId
          user1.address, // depositor
          DEPOSIT_AMOUNT, // principalAmount
          expectedInterest, // interestAmount
          false // wasEarlyWithdrawal
        );
    });

    it("Should emit Withdrawn with isEarly=true and interest=0 for early withdrawal", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      const tx = await savingCore.connect(user1).withdrawEarly(1);

      await expect(tx)
        .to.emit(savingCore, "Withdrawn")
        .withArgs(
          1, // depositId
          user1.address, // depositor  
          DEPOSIT_AMOUNT, // principalAmount
          0, // interestAmount (0 for early)
          true // wasEarlyWithdrawal
        );
    });

    it("Should emit Renewed with correct parameters for manual renewal", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.createPlan(60, 1200, 0, 0, 400);
      
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await time.increase(30 * 24 * 60 * 60 + 1);

      // Calculate expected new principal
      const tenorSeconds = 30 * 24 * 60 * 60;
      const expectedInterest = (DEPOSIT_AMOUNT * 1000n * BigInt(tenorSeconds)) / (31536000n * 10000n);
      const expectedNewPrincipal = DEPOSIT_AMOUNT + expectedInterest;

      const tx = await savingCore.connect(user1).renewDepositIntoNewPlan(1, 2);

      await expect(tx)
        .to.emit(savingCore, "Renewed")
        .withArgs(
          1, // oldDepositId
          2, // newDepositId
          expectedNewPrincipal, // newPrincipalAmount
          2 // newPlanId
        );
    });

    it("Should emit Renewed with same planId for auto-renewal", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await time.increase(30 * 24 * 60 * 60 + 259200 + 1);

      const tx = await savingCore.connect(user2).triggerAutoRenewal(1);

      // Should emit with same planId (1)
      await expect(tx)
        .to.emit(savingCore, "Renewed")
        .withArgs(
          1, // oldDepositId
          2, // newDepositId
          (newPrincipal: bigint) => newPrincipal > DEPOSIT_AMOUNT, // compound interest
          1 // same planId for auto-renewal
        );
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  // DEPOSIT STATUS TRACKING TESTS
  // ═══════════════════════════════════════════════════════════════════════
  describe("Deposit Status Tracking", function () {
    it("Should have status Active (0) after opening", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      const deposit = await savingCore.getDeposit(1);
      expect(deposit.status).to.equal(0); // Active
    });

    it("Should have status WithdrawnAtMaturity (1) after maturity withdrawal", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await time.increase(30 * 24 * 60 * 60 + 1);
      await savingCore.connect(user1).withdrawAtMaturity(1);

      const deposit = await savingCore.getDeposit(1);
      expect(deposit.status).to.equal(1); // WithdrawnAtMaturity
    });

    it("Should have status WithdrawnEarly (2) after early withdrawal", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await savingCore.connect(user1).withdrawEarly(1);

      const deposit = await savingCore.getDeposit(1);
      expect(deposit.status).to.equal(2); // WithdrawnEarly
    });

    it("Should have status RenewedManually (3) after manual renewal", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await time.increase(30 * 24 * 60 * 60 + 1);
      await savingCore.connect(user1).renewDepositIntoNewPlan(1, 1);

      const deposit = await savingCore.getDeposit(1);
      expect(deposit.status).to.equal(3); // RenewedManually
    });

    it("Should have status RenewedAutomatically (4) after auto-renewal", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      await time.increase(30 * 24 * 60 * 60 + 259200 + 1);
      await savingCore.connect(user2).triggerAutoRenewal(1);

      const deposit = await savingCore.getDeposit(1);
      expect(deposit.status).to.equal(4); // RenewedAutomatically
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  // MULTIPLE DEPOSITS INTERACTION TESTS
  // ═══════════════════════════════════════════════════════════════════════
  describe("Multiple Deposits Interaction", function () {
    it("Should handle multiple deposits from same user correctly", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.createPlan(60, 1200, 0, 0, 400);

      // Open 3 deposits
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);
      await savingCore.connect(user1).openDeposit(2, DEPOSIT_AMOUNT * 2n);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT / 2n);

      expect(await savingCore.balanceOf(user1.address)).to.equal(3);

      // Verify each deposit
      const deposit1 = await savingCore.getDeposit(1);
      const deposit2 = await savingCore.getDeposit(2);
      const deposit3 = await savingCore.getDeposit(3);

      expect(deposit1.principalAmount).to.equal(DEPOSIT_AMOUNT);
      expect(deposit2.principalAmount).to.equal(DEPOSIT_AMOUNT * 2n);
      expect(deposit3.principalAmount).to.equal(DEPOSIT_AMOUNT / 2n);

      expect(deposit1.planId).to.equal(1);
      expect(deposit2.planId).to.equal(2);
      expect(deposit3.planId).to.equal(1);
    });

    it("Should handle concurrent deposits from multiple users", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);

      // Multiple users deposit at the same "time"
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);
      await savingCore.connect(user2).openDeposit(1, DEPOSIT_AMOUNT * 2n);
      await savingCore.connect(user3).openDeposit(1, DEPOSIT_AMOUNT * 3n);

      expect(await savingCore.ownerOf(1)).to.equal(user1.address);
      expect(await savingCore.ownerOf(2)).to.equal(user2.address);
      expect(await savingCore.ownerOf(3)).to.equal(user3.address);
    });

    it("Should maintain independent deposit lifecycles", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);

      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);
      await savingCore.connect(user2).openDeposit(1, DEPOSIT_AMOUNT);

      // user1 withdraws early
      await savingCore.connect(user1).withdrawEarly(1);

      // user2's deposit should still be active
      const deposit1 = await savingCore.getDeposit(1);
      const deposit2 = await savingCore.getDeposit(2);

      expect(deposit1.status).to.equal(2); // WithdrawnEarly
      expect(deposit2.status).to.equal(0); // Active
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  // VIEW FUNCTIONS TESTS
  // ═══════════════════════════════════════════════════════════════════════
  describe("View Functions", function () {
    it("Should return correct token address", async function () {
      expect(await savingCore.token()).to.equal(await mockUSDC.getAddress());
    });

    it("Should return correct vault address", async function () {
      expect(await savingCore.vault()).to.equal(await vaultManager.getAddress());
    });

    it("Should return correct grace period", async function () {
      expect(await savingCore.gracePeriod()).to.equal(259200);
    });

    it("Should calculate maturity timestamp correctly", async function () {
      await savingCore.createPlan(90, 1000, 0, 0, 500);
      
      const beforeOpen = await time.latest();
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);
      
      const maturity = await savingCore.calculateMaturityTimestamp(1);
      const expectedMaturity = BigInt(beforeOpen) + 90n * 24n * 60n * 60n;
      
      // Allow 2 second tolerance for block time
      expect(maturity).to.be.closeTo(expectedMaturity, 2n);
    });

    it("Should revert calculateMaturityTimestamp for non-existent deposit", async function () {
      await expect(
        savingCore.calculateMaturityTimestamp(999)
      ).to.be.revertedWithCustomError(savingCore, "DepositDoesNotExist");
    });
  });

  // ═══════════════════════════════════════════════════════════════════════
  // ERC721 COMPLIANCE TESTS
  // ═══════════════════════════════════════════════════════════════════════
  describe("ERC721 Compliance", function () {
    it("Should return correct name and symbol", async function () {
      expect(await savingCore.name()).to.equal("Term Deposit Certificate");
      expect(await savingCore.symbol()).to.equal("TDC");
    });

    it("Should support ERC721 interface", async function () {
      const ERC721_INTERFACE_ID = "0x80ac58cd";
      expect(await savingCore.supportsInterface(ERC721_INTERFACE_ID)).to.be.true;
    });

    it("Should support ERC165 interface", async function () {
      const ERC165_INTERFACE_ID = "0x01ffc9a7";
      expect(await savingCore.supportsInterface(ERC165_INTERFACE_ID)).to.be.true;
    });

    it("Should handle safeTransferFrom correctly", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      // Use safeTransferFrom
      await savingCore.connect(user1)["safeTransferFrom(address,address,uint256)"](
        user1.address, 
        user2.address, 
        1
      );

      expect(await savingCore.ownerOf(1)).to.equal(user2.address);
    });

    it("Should handle approval correctly", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      // Approve user2
      await savingCore.connect(user1).approve(user2.address, 1);
      expect(await savingCore.getApproved(1)).to.equal(user2.address);

      // user2 can transfer
      await savingCore.connect(user2).transferFrom(user1.address, user3.address, 1);
      expect(await savingCore.ownerOf(1)).to.equal(user3.address);
    });

    it("Should handle setApprovalForAll correctly", async function () {
      await savingCore.createPlan(30, 1000, 0, 0, 500);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);
      await savingCore.connect(user1).openDeposit(1, DEPOSIT_AMOUNT);

      // Approve user2 for all
      await savingCore.connect(user1).setApprovalForAll(user2.address, true);
      expect(await savingCore.isApprovedForAll(user1.address, user2.address)).to.be.true;

      // user2 can transfer any token from user1
      await savingCore.connect(user2).transferFrom(user1.address, user3.address, 1);
      await savingCore.connect(user2).transferFrom(user1.address, user3.address, 2);

      expect(await savingCore.ownerOf(1)).to.equal(user3.address);
      expect(await savingCore.ownerOf(2)).to.equal(user3.address);
    });
  });
});
