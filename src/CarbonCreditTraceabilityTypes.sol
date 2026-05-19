// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

library CarbonCreditTraceabilityTypes {
    bytes32 internal constant INVARIANT_ID = keccak256("CARBON_CREDIT_TRACEABILITY_VERIFICATION_V1");

    uint8 internal constant STATUS_OK = 1;
    uint8 internal constant STATUS_REGISTRY_INACTIVE = 2;
    uint8 internal constant STATUS_TARGET_MISSING = 3;
    uint8 internal constant STATUS_METRICS_CALL_FAILED = 4;
    uint8 internal constant STATUS_INVALID_METRICS = 5;
    uint8 internal constant STATUS_ALREADY_PAUSED = 6;

    uint8 internal constant SEVERITY_WARNING = 1;
    uint8 internal constant SEVERITY_HIGH = 2;
    uint8 internal constant SEVERITY_CRITICAL = 3;

    bytes32 internal constant REASON_INVALID_SAMPLE_WINDOW = bytes32(uint256(1 << 0));
    bytes32 internal constant REASON_REGISTRY_INACTIVE = bytes32(uint256(1 << 1));
    bytes32 internal constant REASON_TARGET_MISSING = bytes32(uint256(1 << 2));
    bytes32 internal constant REASON_METRICS_FAILED = bytes32(uint256(1 << 3));
    bytes32 internal constant REASON_INVALID_METRICS = bytes32(uint256(1 << 4));
    bytes32 internal constant REASON_ALREADY_PAUSED = bytes32(uint256(1 << 5));
    bytes32 internal constant REASON_MISSING_VERIFICATION = bytes32(uint256(1 << 6));
    bytes32 internal constant REASON_UNAUTHORIZED_VERIFIER = bytes32(uint256(1 << 7));
    bytes32 internal constant REASON_BROKEN_TRACE_CHAIN = bytes32(uint256(1 << 8));
    bytes32 internal constant REASON_BACKING_MISMATCH = bytes32(uint256(1 << 9));
    bytes32 internal constant REASON_DUPLICATE_RETIREMENT = bytes32(uint256(1 << 10));
    bytes32 internal constant REASON_STALE_VERIFICATION = bytes32(uint256(1 << 11));
    bytes32 internal constant REASON_INVALID_PROJECT = bytes32(uint256(1 << 12));
    bytes32 internal constant REASON_INVALID_METHODOLOGY = bytes32(uint256(1 << 13));

    struct CollectOutput {
        uint8 schemaVersion;
        uint8 status;
        bytes32 invariantId;
        bytes32 environmentId;
        address creditToken;
        uint256 blockNumber;
        uint256 blockTimestamp;
        bytes32 batchId;
        bytes32 projectId;
        uint256 vintage;
        bytes32 methodologyId;
        address issuer;
        address verifier;
        address currentOwner;
        address recordedOwnerBeforeTransfer;
        uint256 tokenSupplyForBatch;
        uint256 registryBackingForBatch;
        uint256 retiredAmount;
        uint256 transferredAmount;
        uint256 bridgedAmount;
        uint256 lastTransferAmount;
        address lastTransferFrom;
        address lastTransferTo;
        uint256 lastVerificationTimestamp;
        bytes32 lastVerificationHash;
        bytes32 lastRegistryProofHash;
        bytes32 retirementId;
        uint256 verifiedRemainingAmount;
        bool verifierApproved;
        bool projectApproved;
        bool methodologyApproved;
        bool batchFrozen;
        bool readsOk;
        bool paused;
    }

    struct TraceabilityIncident {
        bytes32 invariantId;
        bytes32 environmentId;
        address creditToken;
        bytes32 batchId;
        bytes32 projectId;
        uint256 vintage;
        address verifier;
        address currentOwner;
        uint256 affectedAmount;
        bytes32 reasonBitmap;
        bytes extraData;
    }
}
