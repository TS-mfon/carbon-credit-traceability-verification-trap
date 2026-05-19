// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./CarbonCreditTraceabilityTypes.sol";

interface ICarbonCreditEmergencyController {
    function freezeBatch(bytes32 batchId) external;
    function pauseBatchTransfers(bytes32 batchId) external;
    function pauseBatchRetirements(bytes32 batchId) external;
    function markBatchDisputed(bytes32 batchId, bytes32 reasonBitmap) external;
    function pauseMinting() external;
    function pauseBridgeIn() external;
    function pauseBridgeOut() external;
    function revokeVerifier(address verifier) external;
    function batchFrozen(bytes32 batchId) external view returns (bool);
    function batchTransfersPaused(bytes32 batchId) external view returns (bool);
    function batchRetirementsPaused(bytes32 batchId) external view returns (bool);
}

interface ICarbonCreditResponseRegistry {
    function active() external view returns (bool);
    function environmentId() external view returns (bytes32);
    function monitoredTarget() external view returns (address);
    function responseExecutor() external view returns (address);
}

contract CarbonCreditTraceabilityResponse {
    error NotDrosera();
    error WrongInvariant();
    error WrongEnvironment();
    error WrongTarget();
    error WrongResponseExecutor();
    error RegistryInactive();
    error NonActionableIncident();
    error TargetHasNoCode();
    error DuplicateIncident();
    error FreezeDidNotTakeEffect();

    ICarbonCreditResponseRegistry public immutable REGISTRY;
    address public immutable DROSERA_CALLER;
    mapping(bytes32 => bool) public handledIncident;

    event IncidentHandled(bytes32 indexed incidentHash, bytes32 indexed batchId, bytes32 reasons);

    constructor(address registry_, address droseraCaller_) {
        require(registry_ != address(0), "zero registry");
        require(droseraCaller_ != address(0), "zero drosera");
        REGISTRY = ICarbonCreditResponseRegistry(registry_);
        DROSERA_CALLER = droseraCaller_;
    }

    modifier onlyDrosera() {
        if (msg.sender != DROSERA_CALLER) revert NotDrosera();
        _;
    }

    function handleTraceabilityIncident(CarbonCreditTraceabilityTypes.TraceabilityIncident calldata incident) external onlyDrosera {
        bytes32 incidentHash = keccak256(abi.encode(incident));
        if (handledIncident[incidentHash]) revert DuplicateIncident();
        handledIncident[incidentHash] = true;

        if (incident.invariantId != CarbonCreditTraceabilityTypes.INVARIANT_ID) revert WrongInvariant();
        if (!REGISTRY.active()) revert RegistryInactive();
        if (incident.environmentId != REGISTRY.environmentId()) revert WrongEnvironment();
        if (incident.creditToken != REGISTRY.monitoredTarget()) revert WrongTarget();
        if (REGISTRY.responseExecutor() != address(this)) revert WrongResponseExecutor();
        if ((incident.reasonBitmap & _responseReasons()) == bytes32(0)) revert NonActionableIncident();
        if (incident.creditToken.code.length == 0) revert TargetHasNoCode();

        ICarbonCreditEmergencyController controller = ICarbonCreditEmergencyController(incident.creditToken);
        controller.freezeBatch(incident.batchId);
        controller.pauseBatchTransfers(incident.batchId);
        controller.pauseBatchRetirements(incident.batchId);
        controller.markBatchDisputed(incident.batchId, incident.reasonBitmap);

        if (
            (incident.reasonBitmap & CarbonCreditTraceabilityTypes.REASON_UNAUTHORIZED_VERIFIER) != bytes32(0) ||
            (incident.reasonBitmap & CarbonCreditTraceabilityTypes.REASON_INVALID_PROJECT) != bytes32(0) ||
            (incident.reasonBitmap & CarbonCreditTraceabilityTypes.REASON_INVALID_METHODOLOGY) != bytes32(0)
        ) {
            controller.pauseMinting();
            controller.pauseBridgeIn();
            controller.pauseBridgeOut();
            controller.revokeVerifier(incident.verifier);
        }

        if (
            !controller.batchFrozen(incident.batchId) ||
            !controller.batchTransfersPaused(incident.batchId) ||
            !controller.batchRetirementsPaused(incident.batchId)
        ) revert FreezeDidNotTakeEffect();

        emit IncidentHandled(incidentHash, incident.batchId, incident.reasonBitmap);
    }

    function _responseReasons() internal pure returns (bytes32) {
        return CarbonCreditTraceabilityTypes.REASON_MISSING_VERIFICATION
            | CarbonCreditTraceabilityTypes.REASON_UNAUTHORIZED_VERIFIER
            | CarbonCreditTraceabilityTypes.REASON_BROKEN_TRACE_CHAIN
            | CarbonCreditTraceabilityTypes.REASON_BACKING_MISMATCH
            | CarbonCreditTraceabilityTypes.REASON_DUPLICATE_RETIREMENT
            | CarbonCreditTraceabilityTypes.REASON_INVALID_PROJECT
            | CarbonCreditTraceabilityTypes.REASON_INVALID_METHODOLOGY;
    }
}
