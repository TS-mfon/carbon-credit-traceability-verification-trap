// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./CarbonCreditTraceabilityDeployConfig.sol";
import "./CarbonCreditTraceabilityTypes.sol";
import "./ITrap.sol";

interface ICarbonCreditRegistry {
    function active() external view returns (bool);
    function environmentId() external view returns (bytes32);
    function monitoredTarget() external view returns (address);
}

interface ICarbonCreditTraceabilityMetrics {
    function carbonCreditBatchMetrics() external view returns (CarbonCreditTraceabilityTypes.CollectOutput memory);
}

contract CarbonCreditTraceabilityTrap is ITrap {
    uint8 public constant SCHEMA_VERSION = 1;
    uint256 public constant REQUIRED_SAMPLES = 3;
    uint256 public constant MAX_BLOCK_GAP = 25;
    uint256 public constant COLLECT_OUTPUT_ENCODED_SIZE = 34 * 32;
    uint256 public constant BACKING_TOLERANCE = 1 ether;
    uint256 public constant MAX_VERIFICATION_AGE = 30 days;

    bytes32 public constant RESPONSE_REASONS =
        CarbonCreditTraceabilityTypes.REASON_MISSING_VERIFICATION |
        CarbonCreditTraceabilityTypes.REASON_UNAUTHORIZED_VERIFIER |
        CarbonCreditTraceabilityTypes.REASON_BROKEN_TRACE_CHAIN |
        CarbonCreditTraceabilityTypes.REASON_BACKING_MISMATCH |
        CarbonCreditTraceabilityTypes.REASON_DUPLICATE_RETIREMENT |
        CarbonCreditTraceabilityTypes.REASON_INVALID_PROJECT |
        CarbonCreditTraceabilityTypes.REASON_INVALID_METHODOLOGY;

    function collect() external view returns (bytes memory) {
        address registry = CarbonCreditTraceabilityDeployConfig.REGISTRY;
        CarbonCreditTraceabilityTypes.CollectOutput memory out;
        out.schemaVersion = SCHEMA_VERSION;
        out.invariantId = CarbonCreditTraceabilityTypes.INVARIANT_ID;
        out.creditToken = CarbonCreditTraceabilityDeployConfig.CREDIT_TOKEN;
        out.blockNumber = block.number;
        out.blockTimestamp = block.timestamp;
        out.readsOk = false;

        bool active;
        try ICarbonCreditRegistry(registry).active() returns (bool value) {
            active = value;
        } catch {
            out.status = CarbonCreditTraceabilityTypes.STATUS_METRICS_CALL_FAILED;
            return abi.encode(out);
        }
        if (!active) {
            out.status = CarbonCreditTraceabilityTypes.STATUS_REGISTRY_INACTIVE;
            return abi.encode(out);
        }
        try ICarbonCreditRegistry(registry).environmentId() returns (bytes32 environmentId) {
            out.environmentId = environmentId;
        } catch {
            out.status = CarbonCreditTraceabilityTypes.STATUS_METRICS_CALL_FAILED;
            return abi.encode(out);
        }

        address target;
        try ICarbonCreditRegistry(registry).monitoredTarget() returns (address value) {
            target = value;
        } catch {
            out.status = CarbonCreditTraceabilityTypes.STATUS_METRICS_CALL_FAILED;
            return abi.encode(out);
        }
        if (target == address(0)) {
            out.status = CarbonCreditTraceabilityTypes.STATUS_TARGET_MISSING;
            return abi.encode(out);
        }

        try ICarbonCreditTraceabilityMetrics(target).carbonCreditBatchMetrics() returns (
            CarbonCreditTraceabilityTypes.CollectOutput memory metrics
        ) {
            out = metrics;
            out.schemaVersion = SCHEMA_VERSION;
            out.invariantId = CarbonCreditTraceabilityTypes.INVARIANT_ID;
            if (out.creditToken == address(0)) out.creditToken = CarbonCreditTraceabilityDeployConfig.CREDIT_TOKEN;
            if (out.blockNumber == 0) out.blockNumber = block.number;
            if (out.blockTimestamp == 0) out.blockTimestamp = block.timestamp;
            out.status = metrics.paused ? CarbonCreditTraceabilityTypes.STATUS_ALREADY_PAUSED : CarbonCreditTraceabilityTypes.STATUS_OK;
        } catch {
            out.status = CarbonCreditTraceabilityTypes.STATUS_METRICS_CALL_FAILED;
        }
        return abi.encode(out);
    }

    function shouldRespond(bytes[] calldata data) external pure returns (bool, bytes memory) {
        if (data.length != REQUIRED_SAMPLES) return (false, bytes(""));

        (bool currentOk, CarbonCreditTraceabilityTypes.CollectOutput memory current) = _decode(data[0]);
        (bool previousOk, CarbonCreditTraceabilityTypes.CollectOutput memory previous) = _decode(data[1]);
        (bool oldestOk, CarbonCreditTraceabilityTypes.CollectOutput memory oldest) = _decode(data[REQUIRED_SAMPLES - 1]);
        if (!currentOk || !previousOk || !oldestOk) return (false, bytes(""));
        if (!_validWindow(data)) return (false, bytes(""));
        if (current.schemaVersion != SCHEMA_VERSION || current.invariantId != CarbonCreditTraceabilityTypes.INVARIANT_ID) {
            return (false, bytes(""));
        }
        if (!current.readsOk || current.status != CarbonCreditTraceabilityTypes.STATUS_OK || current.paused) {
            return (false, bytes(""));
        }

        bytes32 reasons = _criticalReasons(current, previous, oldest);
        if ((reasons & RESPONSE_REASONS) == bytes32(0)) return (false, bytes(""));

        uint8 severity = CarbonCreditTraceabilityTypes.SEVERITY_HIGH;
        if (
            (reasons & CarbonCreditTraceabilityTypes.REASON_BACKING_MISMATCH) != bytes32(0) ||
            (reasons & CarbonCreditTraceabilityTypes.REASON_DUPLICATE_RETIREMENT) != bytes32(0) ||
            (reasons & CarbonCreditTraceabilityTypes.REASON_BROKEN_TRACE_CHAIN) != bytes32(0)
        ) {
            severity = CarbonCreditTraceabilityTypes.SEVERITY_CRITICAL;
        }

        return _incident(severity, reasons, current);
    }

    function shouldAlert(bytes[] calldata data) external pure returns (bool, bytes memory) {
        if (data.length != REQUIRED_SAMPLES) {
            return _syntheticAlert(
                CarbonCreditTraceabilityTypes.REASON_INVALID_SAMPLE_WINDOW,
                CarbonCreditTraceabilityTypes.STATUS_INVALID_METRICS
            );
        }

        (bool currentOk, CarbonCreditTraceabilityTypes.CollectOutput memory current) = _decode(data[0]);
        if (!currentOk) {
            return _syntheticAlert(
                CarbonCreditTraceabilityTypes.REASON_INVALID_METRICS,
                CarbonCreditTraceabilityTypes.STATUS_INVALID_METRICS
            );
        }

        bytes32 reasons;
        if (!_validWindow(data)) reasons |= CarbonCreditTraceabilityTypes.REASON_INVALID_SAMPLE_WINDOW;
        if (current.schemaVersion != SCHEMA_VERSION || current.invariantId != CarbonCreditTraceabilityTypes.INVARIANT_ID) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_INVALID_METRICS;
        }
        if (current.status == CarbonCreditTraceabilityTypes.STATUS_REGISTRY_INACTIVE) reasons |= CarbonCreditTraceabilityTypes.REASON_REGISTRY_INACTIVE;
        if (current.status == CarbonCreditTraceabilityTypes.STATUS_TARGET_MISSING) reasons |= CarbonCreditTraceabilityTypes.REASON_TARGET_MISSING;
        if (current.status == CarbonCreditTraceabilityTypes.STATUS_METRICS_CALL_FAILED) reasons |= CarbonCreditTraceabilityTypes.REASON_METRICS_FAILED;
        if (current.status == CarbonCreditTraceabilityTypes.STATUS_INVALID_METRICS || !current.readsOk) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_INVALID_METRICS;
        }
        if (current.status == CarbonCreditTraceabilityTypes.STATUS_ALREADY_PAUSED || current.paused) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_ALREADY_PAUSED;
        }
        if (
            current.lastVerificationTimestamp > 0 &&
            current.blockTimestamp > current.lastVerificationTimestamp &&
            current.blockTimestamp - current.lastVerificationTimestamp > MAX_VERIFICATION_AGE
        ) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_STALE_VERIFICATION;
        }
        if (reasons == bytes32(0)) return (false, bytes(""));
        return _incident(CarbonCreditTraceabilityTypes.SEVERITY_WARNING, reasons, current);
    }

    function decodeAlertOutput(bytes calldata data)
        external
        pure
        returns (CarbonCreditTraceabilityTypes.TraceabilityIncident memory)
    {
        return abi.decode(data, (CarbonCreditTraceabilityTypes.TraceabilityIncident));
    }

    function _criticalReasons(
        CarbonCreditTraceabilityTypes.CollectOutput memory current,
        CarbonCreditTraceabilityTypes.CollectOutput memory previous,
        CarbonCreditTraceabilityTypes.CollectOutput memory oldest
    ) internal pure returns (bytes32 reasons) {
        if (current.tokenSupplyForBatch > 0 && current.lastVerificationHash == bytes32(0)) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_MISSING_VERIFICATION;
        }
        if (current.lastVerificationHash != bytes32(0) && !current.verifierApproved) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_UNAUTHORIZED_VERIFIER;
        }
        if (
            current.tokenSupplyForBatch > 0 &&
            !current.projectApproved &&
            (current.lastTransferAmount > 0 || current.bridgedAmount > 0 || current.transferredAmount > 0)
        ) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_INVALID_PROJECT;
        }
        if (
            current.tokenSupplyForBatch > 0 &&
            !current.methodologyApproved &&
            (current.lastTransferAmount > 0 || current.bridgedAmount > 0 || current.transferredAmount > 0)
        ) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_INVALID_METHODOLOGY;
        }
        if (current.lastTransferAmount > 0 && current.lastTransferFrom != current.recordedOwnerBeforeTransfer) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_BROKEN_TRACE_CHAIN;
        }
        if (
            current.batchId != previous.batchId ||
            current.projectId != previous.projectId ||
            current.methodologyId != previous.methodologyId
        ) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_BROKEN_TRACE_CHAIN;
        }
        if (
            current.lastRegistryProofHash != bytes32(0) &&
            previous.lastRegistryProofHash != bytes32(0) &&
            current.lastRegistryProofHash != previous.lastRegistryProofHash &&
            current.lastVerificationTimestamp <= previous.lastVerificationTimestamp
        ) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_BROKEN_TRACE_CHAIN;
        }
        if (
            current.tokenSupplyForBatch + current.retiredAmount >
            current.registryBackingForBatch + BACKING_TOLERANCE
        ) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_BACKING_MISMATCH;
        }
        if (
            current.retirementId != bytes32(0) &&
            (current.retirementId == previous.retirementId || current.retirementId == oldest.retirementId) &&
            current.retiredAmount > previous.retiredAmount
        ) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_DUPLICATE_RETIREMENT;
        }
        if (current.retiredAmount > current.verifiedRemainingAmount) {
            reasons |= CarbonCreditTraceabilityTypes.REASON_DUPLICATE_RETIREMENT;
        }
    }

    function _validWindow(bytes[] calldata data) internal pure returns (bool) {
        (bool okPrevious, CarbonCreditTraceabilityTypes.CollectOutput memory previous) = _decode(data[0]);
        if (!okPrevious) return false;
        for (uint256 i = 1; i < data.length; i++) {
            (bool okSample, CarbonCreditTraceabilityTypes.CollectOutput memory sample) = _decode(data[i]);
            if (!okSample) return false;
            if (sample.schemaVersion != SCHEMA_VERSION) return false;
            if (sample.environmentId != previous.environmentId) return false;
            if (sample.creditToken != previous.creditToken) return false;
            if (previous.blockNumber <= sample.blockNumber) return false;
            if (previous.blockNumber - sample.blockNumber > MAX_BLOCK_GAP) return false;
            previous = sample;
        }
        return true;
    }

    function _decode(bytes calldata raw)
        internal
        pure
        returns (bool, CarbonCreditTraceabilityTypes.CollectOutput memory out)
    {
        if (raw.length != COLLECT_OUTPUT_ENCODED_SIZE) return (false, out);
        out.schemaVersion = uint8(_uintAt(raw, 0));
        out.status = uint8(_uintAt(raw, 1));
        out.invariantId = _wordAt(raw, 2);
        out.environmentId = _wordAt(raw, 3);
        out.creditToken = _addressAt(raw, 4);
        out.blockNumber = _uintAt(raw, 5);
        out.blockTimestamp = _uintAt(raw, 6);
        out.batchId = _wordAt(raw, 7);
        out.projectId = _wordAt(raw, 8);
        out.vintage = _uintAt(raw, 9);
        out.methodologyId = _wordAt(raw, 10);
        out.issuer = _addressAt(raw, 11);
        out.verifier = _addressAt(raw, 12);
        out.currentOwner = _addressAt(raw, 13);
        out.recordedOwnerBeforeTransfer = _addressAt(raw, 14);
        out.tokenSupplyForBatch = _uintAt(raw, 15);
        out.registryBackingForBatch = _uintAt(raw, 16);
        out.retiredAmount = _uintAt(raw, 17);
        out.transferredAmount = _uintAt(raw, 18);
        out.bridgedAmount = _uintAt(raw, 19);
        out.lastTransferAmount = _uintAt(raw, 20);
        out.lastTransferFrom = _addressAt(raw, 21);
        out.lastTransferTo = _addressAt(raw, 22);
        out.lastVerificationTimestamp = _uintAt(raw, 23);
        out.lastVerificationHash = _wordAt(raw, 24);
        out.lastRegistryProofHash = _wordAt(raw, 25);
        out.retirementId = _wordAt(raw, 26);
        out.verifiedRemainingAmount = _uintAt(raw, 27);
        out.verifierApproved = _uintAt(raw, 28) != 0;
        out.projectApproved = _uintAt(raw, 29) != 0;
        out.methodologyApproved = _uintAt(raw, 30) != 0;
        out.batchFrozen = _uintAt(raw, 31) != 0;
        out.readsOk = _uintAt(raw, 32) != 0;
        out.paused = _uintAt(raw, 33) != 0;
        return (true, out);
    }

    function _wordAt(bytes calldata raw, uint256 index) internal pure returns (bytes32 word) {
        assembly {
            word := calldataload(add(raw.offset, mul(index, 32)))
        }
    }

    function _uintAt(bytes calldata raw, uint256 index) internal pure returns (uint256) {
        return uint256(_wordAt(raw, index));
    }

    function _addressAt(bytes calldata raw, uint256 index) internal pure returns (address) {
        return address(uint160(uint256(_wordAt(raw, index))));
    }

    function _affectedAmount(CarbonCreditTraceabilityTypes.CollectOutput memory current) internal pure returns (uint256) {
        if (current.lastTransferAmount > 0) return current.lastTransferAmount;
        if (current.retiredAmount > current.verifiedRemainingAmount) {
            return current.retiredAmount - current.verifiedRemainingAmount;
        }
        return current.tokenSupplyForBatch;
    }

    function _incident(uint8 severity, bytes32 reasons, CarbonCreditTraceabilityTypes.CollectOutput memory current)
        internal
        pure
        returns (bool, bytes memory)
    {
        return (
            true,
            abi.encode(
                CarbonCreditTraceabilityTypes.TraceabilityIncident({
                    invariantId: CarbonCreditTraceabilityTypes.INVARIANT_ID,
                    environmentId: current.environmentId,
                    creditToken: current.creditToken,
                    batchId: current.batchId,
                    projectId: current.projectId,
                    vintage: current.vintage,
                    verifier: current.verifier,
                    currentOwner: current.currentOwner,
                    affectedAmount: _affectedAmount(current),
                    reasonBitmap: reasons,
                    extraData: abi.encode(severity, current.methodologyId, current.lastRegistryProofHash)
                })
            )
        );
    }

    function _syntheticAlert(bytes32 reasons, uint8 status) internal pure returns (bool, bytes memory) {
        return (
            true,
            abi.encode(
                CarbonCreditTraceabilityTypes.TraceabilityIncident({
                    invariantId: CarbonCreditTraceabilityTypes.INVARIANT_ID,
                    environmentId: bytes32(0),
                    creditToken: address(0),
                    batchId: bytes32(0),
                    projectId: bytes32(0),
                    vintage: 0,
                    verifier: address(0),
                    currentOwner: address(0),
                    affectedAmount: 0,
                    reasonBitmap: reasons,
                    extraData: abi.encode(CarbonCreditTraceabilityTypes.SEVERITY_WARNING, status)
                })
            )
        );
    }
}
