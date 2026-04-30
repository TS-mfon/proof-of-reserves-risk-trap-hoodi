# Proof-of-Reserves Risk Trap for Drosera Hoodi

This repository contains a Drosera Trap for detecting proof-of-reserves risk on Hoodi. It monitors reserve and liability attestations, computes reserve coverage in basis points, assigns severity, and returns a compact response payload that a response contract can consume without decoding a large struct.

The trap is designed for PoR systems where reserve and liability proofs are published on-chain through attestation contracts. For off-chain reserves, the trap monitors the attestation contract only. It can detect stale, unsafe, or deteriorating attestations, but it cannot independently prove that an off-chain custodian holds assets unless that proof is available on-chain.

## Deployed Hoodi Configuration

Drosera trap config:

- Trap config: `0xCeBFf4a7a993d8AC5059D9030Af31D5Fa496A6a3`
- Response contract: `0x28696a881D57BC3Ed88AbE082a82934d8b82E893`
- Registry: `0x2d46d1ED4eC91593889f106b0a3aF1BF38a4458d`
- Reserve attestation mock: `0x0f36aa1064Cf545eb435E33e4F23dec098362E7C`
- Liability attestation mock: `0x73784e99C0E183499Da4D3E8002CBd6fdadC36B2`
- Reserve token mock: `0x622857B0fEF3FC2aDbEd986194AB74eb624De5f7`
- Reserve wallet: `0xEd9EDd8586b20524CafA4F568413C504C9B03172`

Hoodi network settings in `drosera.toml`:

```toml
ethereum_rpc = "https://ethereum-hoodi-rpc.publicnode.com"
drosera_rpc = "https://relay.hoodi.drosera.io"
eth_chain_id = 560048
drosera_address = "0x91cB447BaFc6e0EA0F4Fe056F5a9b1F14bb06e5D"

[traps.proof_of_reserves_risk_trap_hoodi]
path = "out/ProofOfReservesRiskTrap.sol/ProofOfReservesRiskTrap.json"
response_contract = "0x28696a881D57BC3Ed88AbE082a82934d8b82E893"
response_function = "handlePoRRisk(uint8,uint256,uint256,uint256)"
cooldown_period_blocks = 20
min_number_of_operators = 1
max_number_of_operators = 2
block_sample_size = 4
private_trap = false
whitelist = []
address = "0xCeBFf4a7a993d8AC5059D9030Af31D5Fa496A6a3"
```

## Response Payload

The response contract exposes:

```solidity
function handlePoRRisk(
    uint8 severity,
    uint256 reserveRatioBps,
    uint256 reasonBitmap,
    uint256 blockNumber
) external;
```

The trap returns:

```solidity
abi.encode(severity, reserveRatioBps, reasonBitmap, blockNumber)
```

This keeps the Drosera response payload small and stable. The response contract can store or route the alert without needing to decode the full collection sample.

## Severity Levels

```solidity
uint8 constant SEVERITY_NONE = 0;
uint8 constant SEVERITY_WARNING = 1;
uint8 constant SEVERITY_HIGH = 2;
uint8 constant SEVERITY_CRITICAL = 3;
```

Severity is derived from the reason bitmap:

- Critical when reserves are under liabilities.
- High when there is a sharp deterioration and the reserve ratio is below the configured buffer.
- Warning for stale attestations or deterioration that has not crossed the critical threshold.

## Reason Bitmap

```solidity
uint256 constant REASON_UNDERBACKED = 1 << 0;
uint256 constant REASON_BUFFER_BREACH = 1 << 1;
uint256 constant REASON_RESERVE_STALE = 1 << 2;
uint256 constant REASON_LIABILITY_STALE = 1 << 3;
uint256 constant REASON_RATIO_DROP = 1 << 4;
uint256 constant REASON_LIABILITY_SPIKE = 1 << 5;
uint256 constant REASON_RESERVE_OUTFLOW = 1 << 6;
```

The bitmap lets the response contract know why the trap fired while preserving a compact ABI.

Example staged Hoodi result:

- `severity`: `3`
- `reserveRatioBps`: `7391`
- `reasonBitmap`: `115`
- `blockNumber`: `2722613`

`115` means:

- `REASON_UNDERBACKED`
- `REASON_BUFFER_BREACH`
- `REASON_RATIO_DROP`
- `REASON_LIABILITY_SPIKE`
- `REASON_RESERVE_OUTFLOW`

## Monitored Interfaces

The trap expects reserve and liability attestation contracts:

```solidity
interface IReserveAttestation {
    function totalReserves() external view returns (uint256);
    function updatedAt() external view returns (uint256);
}

interface ILiabilityAttestation {
    function totalLiabilities() external view returns (uint256);
    function updatedAt() external view returns (uint256);
}
```

For on-chain reserve wallets, the trap can also read an ERC-20-like balance:

```solidity
interface IERC20Like {
    function balanceOf(address account) external view returns (uint256);
}
```

The on-chain wallet balance is included in `collect()` as additional context, while the core ratio is based on attested reserves and liabilities.

## Detection Logic

The trap collects:

- `totalReserves`
- `totalLiabilities`
- `reserveUpdatedAt`
- `liabilityUpdatedAt`
- `onchainReserveBalance`
- `reserveRatioBps`
- `observedBlockNumber`

The trap rejects:

- inactive registry configuration,
- missing attestation contracts,
- failed attestation calls,
- invalid attestations such as zero liabilities or zero timestamps,
- non-contiguous sample windows,
- reversed sample windows,
- windows where the registry environment or attestation addresses changed.

It triggers when current or trend-based checks produce a non-zero reason bitmap:

- Reserve ratio below 10000 bps.
- Reserve ratio below the configured buffer of 10500 bps.
- Reserve attestation older than `MAX_ATTESTATION_AGE_BLOCKS`.
- Liability attestation older than `MAX_ATTESTATION_AGE_BLOCKS`.
- Reserve ratio drop of at least `RATIO_DROP_BPS`.
- Liability spike of at least `LIABILITY_SPIKE_BPS`.
- Reserve outflow of at least `RESERVE_OUTFLOW_BPS`.

## Repository Layout

```text
src/
  ITrap.sol
  ProofOfReservesRiskTrap.sol
  ProofOfReservesRiskResponse.sol
  ProofOfReservesRiskEnvironmentRegistry.sol
  mocks/
    MockToken.sol
    ProofOfReservesAttestationMock.sol
script/
  DeployHoodiSimulation.s.sol
  StageHoodiPoRRisk.s.sol
test/
  OperationFlytrap.t.sol
drosera.toml
foundry.toml
```

## Build and Test

```bash
forge build
forge test
```

Expected local test result:

```text
8 tests passed; 0 failed
```

The tests cover:

- healthy collection decoding,
- no trigger on healthy windows,
- compact payload generation,
- stale reserve attestation detection,
- rejection of gapped sample windows,
- rejection of reversed sample windows,
- response authorization.

## Drosera Dryrun

Run a Drosera dryrun:

```bash
drosera dryrun
```

Healthy deployed state result before staging:

```text
should_respond: false
collect() gas used: 64,379
shouldRespond() gas used: 51,250
```

After staging the PoR risk condition:

```text
should_respond: true
response_data: 0x0000000000000000000000000000000000000000000000000000000000000003...
collect() gas used: 64,379
shouldRespond() gas used: 51,340
```

Decoded staged payload:

```text
severity = 3
reserveRatioBps = 7391
reasonBitmap = 115
blockNumber = 2722613
```

## Deploy Simulation Contracts

Set a Hoodi private key in your shell and deploy:

```bash
export HOODI_PRIVATE_KEY=<hoodi_private_key>
forge script script/DeployHoodiSimulation.s.sol:DeployHoodiSimulation \
  --rpc-url https://ethereum-hoodi-rpc.publicnode.com \
  --broadcast \
  --legacy \
  --sender <deployer_address> \
  --private-key "$HOODI_PRIVATE_KEY"
```

After deployment, update:

- `ProofOfReservesRiskTrap.REGISTRY`
- `drosera.toml` `response_contract`
- `drosera.toml` trap `address` after applying the Drosera config

## Apply Drosera Trap Config

```bash
export DROSERA_PRIVATE_KEY=<drosera_private_key>
drosera apply --non-interactive
```

Successful apply created the Hoodi trap config:

```text
0xCeBFf4a7a993d8AC5059D9030Af31D5Fa496A6a3
```

Apply transaction:

```text
0x19926577cce17314cd76e2a01ee5265345447e7260b43a4d66bc03b5a5ba923c
```

## Stage a PoR Risk Condition

The staging script simulates a reserve drop, liability spike, and reserve-wallet outflow:

```bash
forge script script/StageHoodiPoRRisk.s.sol:StageHoodiPoRRisk \
  --rpc-url https://ethereum-hoodi-rpc.publicnode.com \
  --broadcast \
  --legacy \
  --sender <deployer_address> \
  --private-key "$HOODI_PRIVATE_KEY" \
  --sig "run(address,address,address,address)" \
  <reserve_attestation> \
  <liability_attestation> \
  <reserve_token> \
  <reserve_wallet>
```

The staged Hoodi run used:

```text
reserve_attestation = 0x0f36aa1064Cf545eb435E33e4F23dec098362E7C
liability_attestation = 0x73784e99C0E183499Da4D3E8002CBd6fdadC36B2
reserve_token = 0x622857B0fEF3FC2aDbEd986194AB74eb624De5f7
reserve_wallet = 0xEd9EDd8586b20524CafA4F568413C504C9B03172
```

Staging transactions mined at block `2722613`.

## Notes for Production Use

- Replace mock attestations with production reserve and liability attestation contracts.
- For off-chain assets, publish reliable on-chain attestations and treat the trap as an attestation monitor, not as direct custody proof.
- Tune threshold constants for the protocol’s reserve policy and expected update cadence.
- Use a response contract that routes critical PoR risk to the appropriate pause, circuit-breaker, or incident-management path.
- Keep the response ABI stable if downstream automation depends on the compact payload.
