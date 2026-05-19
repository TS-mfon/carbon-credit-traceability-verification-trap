// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../src/CarbonCreditTraceabilityMocks.sol";
import "../src/CarbonCreditTraceabilityResponse.sol";
import "../src/CarbonCreditTraceabilityTrap.sol";

interface Vm {
    function etch(address target, bytes calldata newRuntimeBytecode) external;
    function roll(uint256 blockNumber) external;
    function warp(uint256 timestamp) external;
    function expectRevert() external;
}

contract CarbonCreditTraceabilityTrapTest {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    CarbonCreditTraceabilityTrap trap;
    CarbonCreditTraceabilityRegistryMock registry;
    CarbonCreditTraceabilityTargetMock target;

    address constant REGISTRY_ADDR = address(0x1000000000000000000000000000000000000001);

    function setUp() public {
        trap = new CarbonCreditTraceabilityTrap();
        registry = new CarbonCreditTraceabilityRegistryMock();
        vm.etch(REGISTRY_ADDR, address(registry).code);
        registry = CarbonCreditTraceabilityRegistryMock(REGISTRY_ADDR);
        registry.setActive(true);

        target = new CarbonCreditTraceabilityTargetMock();
        registry.setMonitoredTarget(address(target));
        target.configureHealthy(registry.environmentId());
    }

    function testHealthyWindowDoesNotTrigger() public {
        bytes[] memory data = _window();
        (bool respond,) = trap.shouldRespond(data);
        _assertFalse(respond, "healthy");
    }

    function testMissingVerificationTriggers() public {
        bytes[] memory data = new bytes[](3);
        data[2] = trap.collect();
        vm.roll(block.number + 1);
        data[1] = trap.collect();
        target.simulateMissingVerification();
        vm.roll(block.number + 1);
        data[0] = trap.collect();

        (bool respond, bytes memory payload) = trap.shouldRespond(data);
        _assertTrue(respond, "respond");
        CarbonCreditTraceabilityTypes.TraceabilityIncident memory incident = trap.decodeAlertOutput(payload);
        _assertTrue(
            (incident.reasonBitmap & CarbonCreditTraceabilityTypes.REASON_MISSING_VERIFICATION) != bytes32(0),
            "missing verification"
        );
    }

    function testBackingMismatchTriggers() public {
        bytes[] memory data = new bytes[](3);
        data[2] = trap.collect();
        vm.roll(block.number + 1);
        data[1] = trap.collect();
        target.simulateBackingMismatch();
        vm.roll(block.number + 1);
        data[0] = trap.collect();

        (bool respond, bytes memory payload) = trap.shouldRespond(data);
        _assertTrue(respond, "respond");
        CarbonCreditTraceabilityTypes.TraceabilityIncident memory incident = trap.decodeAlertOutput(payload);
        _assertTrue(
            (incident.reasonBitmap & CarbonCreditTraceabilityTypes.REASON_BACKING_MISMATCH) != bytes32(0),
            "backing mismatch"
        );
    }

    function testDuplicateRetirementTriggers() public {
        bytes[] memory data = new bytes[](3);
        data[2] = trap.collect();
        vm.roll(block.number + 1);
        data[1] = trap.collect();
        target.simulateDuplicateRetirement();
        vm.roll(block.number + 1);
        data[0] = trap.collect();

        (bool respond, bytes memory payload) = trap.shouldRespond(data);
        _assertTrue(respond, "respond");
        CarbonCreditTraceabilityTypes.TraceabilityIncident memory incident = trap.decodeAlertOutput(payload);
        _assertTrue(
            (incident.reasonBitmap & CarbonCreditTraceabilityTypes.REASON_DUPLICATE_RETIREMENT) != bytes32(0),
            "duplicate retirement"
        );
    }

    function testStaleVerificationAlertsOnly() public {
        vm.warp(40 days);
        bytes[] memory data = new bytes[](3);
        data[2] = trap.collect();
        vm.roll(block.number + 1);
        data[1] = trap.collect();
        target.simulateStaleVerification(block.timestamp - 31 days);
        vm.warp(block.timestamp + 31 days);
        vm.roll(block.number + 1);
        data[0] = trap.collect();

        (bool respond,) = trap.shouldRespond(data);
        _assertFalse(respond, "stale should not respond");
        (bool alert, bytes memory payload) = trap.shouldAlert(data);
        _assertTrue(alert, "alert");
        CarbonCreditTraceabilityTypes.TraceabilityIncident memory incident = trap.decodeAlertOutput(payload);
        _assertTrue(
            (incident.reasonBitmap & CarbonCreditTraceabilityTypes.REASON_STALE_VERIFICATION) != bytes32(0),
            "stale verification"
        );
    }

    function testOversizedWindowAlerts() public {
        bytes[] memory data = new bytes[](4);
        (bool respond,) = trap.shouldRespond(data);
        _assertFalse(respond, "respond");
        (bool alert, bytes memory payload) = trap.shouldAlert(data);
        _assertTrue(alert, "alert");
        CarbonCreditTraceabilityTypes.TraceabilityIncident memory incident = trap.decodeAlertOutput(payload);
        _assertTrue(
            (incident.reasonBitmap & CarbonCreditTraceabilityTypes.REASON_INVALID_SAMPLE_WINDOW) != bytes32(0),
            "window"
        );
    }

    function testResponseFreezesBatchAndBlocksTransferRetirement() public {
        CarbonCreditTraceabilityResponse response = new CarbonCreditTraceabilityResponse(address(registry), address(this));
        registry.setResponseExecutor(address(response));

        bytes[] memory data = new bytes[](3);
        data[2] = trap.collect();
        vm.roll(block.number + 1);
        data[1] = trap.collect();
        target.simulateBrokenTraceChain();
        vm.roll(block.number + 1);
        data[0] = trap.collect();
        (, bytes memory payload) = trap.shouldRespond(data);

        CarbonCreditTraceabilityTypes.TraceabilityIncident memory incident =
            abi.decode(payload, (CarbonCreditTraceabilityTypes.TraceabilityIncident));
        response.handleTraceabilityIncident(incident);

        _assertTrue(target.batchFrozen(incident.batchId), "batch frozen");
        _assertTrue(target.batchTransfersPaused(incident.batchId), "transfers paused");
        _assertTrue(target.batchRetirementsPaused(incident.batchId), "retirements paused");

        vm.expectRevert();
        target.transferBatchCredits();
        vm.expectRevert();
        target.retireBatchCredits();
    }

    function _window() internal returns (bytes[] memory data) {
        data = new bytes[](3);
        data[2] = trap.collect();
        vm.roll(block.number + 1);
        data[1] = trap.collect();
        vm.roll(block.number + 1);
        data[0] = trap.collect();
    }

    function _assertTrue(bool value, string memory message) internal pure {
        require(value, message);
    }

    function _assertFalse(bool value, string memory message) internal pure {
        require(!value, message);
    }
}
