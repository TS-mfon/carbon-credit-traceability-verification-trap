// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./CarbonCreditTraceabilityTypes.sol";

contract CarbonCreditTraceabilityRegistryMock {
    bool public active;
    bytes32 public environmentId = keccak256("MOCK_CARBON_TRACEABILITY");
    address public monitoredTarget;
    address public responseExecutor;

    function setActive(bool value) external { active = value; }
    function setMonitoredTarget(address value) external { monitoredTarget = value; }
    function setResponseExecutor(address value) external { responseExecutor = value; }
}

contract CarbonCreditTraceabilityTargetMock {
    CarbonCreditTraceabilityTypes.CollectOutput internal metrics;
    mapping(bytes32 => bool) public batchFrozen;
    mapping(bytes32 => bool) public batchTransfersPaused;
    mapping(bytes32 => bool) public batchRetirementsPaused;
    bool public mintingPaused;
    bool public bridgeInPaused;
    bool public bridgeOutPaused;
    bytes32 public disputedBatch;
    bytes32 public disputedReasonBitmap;
    address public revokedVerifier;

    error BatchFrozenError();
    error BatchTransfersPausedError();
    error BatchRetirementsPausedError();

    constructor() {
        metrics.schemaVersion = 1;
        metrics.invariantId = CarbonCreditTraceabilityTypes.INVARIANT_ID;
        metrics.creditToken = address(this);
        metrics.readsOk = true;
    }

    function configureHealthy(bytes32 environmentId) external {
        metrics.environmentId = environmentId;
        metrics.creditToken = address(this);
        metrics.batchId = keccak256("batch-1");
        metrics.projectId = keccak256("project-1");
        metrics.vintage = 2024;
        metrics.methodologyId = keccak256("methodology-1");
        metrics.issuer = address(0x1111);
        metrics.verifier = address(0x2222);
        metrics.currentOwner = address(0x3333);
        metrics.recordedOwnerBeforeTransfer = address(0x1111);
        metrics.tokenSupplyForBatch = 100 ether;
        metrics.registryBackingForBatch = 120 ether;
        metrics.retiredAmount = 10 ether;
        metrics.transferredAmount = 20 ether;
        metrics.bridgedAmount = 0;
        metrics.lastTransferAmount = 20 ether;
        metrics.lastTransferFrom = address(0x1111);
        metrics.lastTransferTo = address(0x3333);
        metrics.lastVerificationTimestamp = block.timestamp;
        metrics.lastVerificationHash = keccak256("verification-1");
        metrics.lastRegistryProofHash = keccak256("registry-proof-1");
        metrics.retirementId = keccak256("retirement-1");
        metrics.verifiedRemainingAmount = 110 ether;
        metrics.verifierApproved = true;
        metrics.projectApproved = true;
        metrics.methodologyApproved = true;
        metrics.batchFrozen = false;
        metrics.readsOk = true;
        metrics.paused = false;
    }

    function simulateMissingVerification() external {
        metrics.lastVerificationHash = bytes32(0);
    }

    function simulateUnauthorizedVerifier() external {
        metrics.verifierApproved = false;
    }

    function simulateBrokenTraceChain() external {
        metrics.lastTransferAmount = 25 ether;
        metrics.lastTransferFrom = address(0x9999);
    }

    function simulateBackingMismatch() external {
        metrics.tokenSupplyForBatch = 150 ether;
        metrics.registryBackingForBatch = 120 ether;
    }

    function simulateDuplicateRetirement() external {
        metrics.retiredAmount = 130 ether;
        metrics.verifiedRemainingAmount = 100 ether;
    }

    function simulateInvalidProject() external {
        metrics.projectApproved = false;
        metrics.lastTransferAmount = 15 ether;
    }

    function simulateInvalidMethodology() external {
        metrics.methodologyApproved = false;
        metrics.lastTransferAmount = 15 ether;
    }

    function simulateStaleVerification(uint256 staleTimestamp) external {
        metrics.lastVerificationTimestamp = staleTimestamp;
    }

    function carbonCreditBatchMetrics() external view returns (CarbonCreditTraceabilityTypes.CollectOutput memory out) {
        out = metrics;
        out.blockNumber = block.number;
        out.blockTimestamp = block.timestamp;
        out.batchFrozen = batchFrozen[metrics.batchId];
    }

    function freezeBatch(bytes32 batchId) external {
        batchFrozen[batchId] = true;
    }

    function pauseBatchTransfers(bytes32 batchId) external {
        batchTransfersPaused[batchId] = true;
    }

    function pauseBatchRetirements(bytes32 batchId) external {
        batchRetirementsPaused[batchId] = true;
    }

    function markBatchDisputed(bytes32 batchId, bytes32 reasonBitmap) external {
        disputedBatch = batchId;
        disputedReasonBitmap = reasonBitmap;
    }

    function pauseMinting() external {
        mintingPaused = true;
    }

    function pauseBridgeIn() external {
        bridgeInPaused = true;
    }

    function pauseBridgeOut() external {
        bridgeOutPaused = true;
    }

    function revokeVerifier(address verifier) external {
        revokedVerifier = verifier;
    }

    function transferBatchCredits() external view {
        if (batchFrozen[metrics.batchId]) revert BatchFrozenError();
        if (batchTransfersPaused[metrics.batchId]) revert BatchTransfersPausedError();
    }

    function retireBatchCredits() external view {
        if (batchFrozen[metrics.batchId]) revert BatchFrozenError();
        if (batchRetirementsPaused[metrics.batchId]) revert BatchRetirementsPausedError();
    }
}
