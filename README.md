# Carbon Credit Traceability & Verification Trap

This trap is a batch-level integrity monitor for tokenized carbon credits. It freezes an affected batch when traceability, approval, verification, backing, or retirement integrity breaks.

## Threat Model

The monitored failure class is narrow and intentional:

- credits are minted or transferred before valid verification exists
- an unapproved verifier is accepted
- ownership or proof lineage becomes internally inconsistent
- tokenized supply plus retirements exceed registry backing
- the same retirement path is consumed more than once
- project or methodology approval becomes invalid while the batch remains live

This trap is about lifecycle integrity, not broad marketplace monitoring.

## Core Invariant

Every live carbon batch must map to:

- one approved project
- one approved methodology
- one approved verifier
- one non-empty registry proof
- a non-broken ownership transition chain
- no duplicate retirement
- no supply/backing mismatch

Core accounting rule:

`tokenSupplyForBatch + retiredAmount <= registryBackingForBatch + BACKING_TOLERANCE`

Transferability rule:

- `verifierApproved == true`
- `projectApproved == true`
- `methodologyApproved == true`
- `lastRegistryProofHash != bytes32(0)`
- `batchFrozen == false`

## Adapter Assumption

The trap expects a compact adapter that exposes one fixed-size snapshot for a single monitored batch through `carbonCreditBatchMetrics()`.

That adapter is part of the trust boundary. It must read the registry, verification, bridge, and token lifecycle state directly and collapse it into bounded metrics. The trap does not try to scan unbounded history itself.

## Response

The response is batch-scoped first:

- `freezeBatch(batchId)`
- `pauseBatchTransfers(batchId)`
- `pauseBatchRetirements(batchId)`
- `markBatchDisputed(batchId, reasonBitmap)`

For broader verifier or registry integrity failures it can also:

- `pauseMinting()`
- `pauseBridgeIn()`
- `pauseBridgeOut()`
- `revokeVerifier(verifier)`

The response validates the Drosera caller, invariant id, environment id, monitored target, and response executor. It rejects duplicate incidents and verifies the batch really became frozen and paused.

## Tests

The test suite proves:

- healthy windows do not trigger
- missing verification triggers
- backing mismatch triggers
- duplicate retirement triggers
- stale verification alerts but does not respond
- oversized windows alert but do not respond
- the response freezes the batch and blocks further transfer and retirement

## Deployment

1. Deploy a registry exposing `active()`, `environmentId()`, `monitoredTarget()`, and `responseExecutor()`.
2. Deploy a trusted batch-integrity adapter exposing `carbonCreditBatchMetrics()`.
3. Generate `CarbonCreditTraceabilityDeployConfig.sol` with the registry and token addresses.
4. Deploy `CarbonCreditTraceabilityResponse(registry, droseraCaller)`.
5. Set the registry response executor to the response contract.
6. Copy `drosera.toml.example` to `drosera.toml` and fill `response_contract`.
7. Build with `forge build`, dryrun with Drosera, then apply.

## Limits

This trap cannot independently prove the off-chain scientific validity of a carbon claim. It can only enforce that the on-chain tokenized batch remains traceable to approved, verified, registry-backed state surfaced by the trusted adapter.
