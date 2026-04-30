// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ITrap} from "./ITrap.sol";

interface IProofOfReservesRiskEnvironmentRegistryView {
    function environmentId() external view returns (bytes32);
    function reserveAttestation() external view returns (address);
    function liabilityAttestation() external view returns (address);
    function reserveToken() external view returns (address);
    function reserveWallet() external view returns (address);
    function active() external view returns (bool);
}

interface IReserveAttestation {
    function totalReserves() external view returns (uint256);
    function updatedAt() external view returns (uint256);
}

interface ILiabilityAttestation {
    function totalLiabilities() external view returns (uint256);
    function updatedAt() external view returns (uint256);
}

interface IERC20Like {
    function balanceOf(address account) external view returns (uint256);
}

contract ProofOfReservesRiskTrap is ITrap {
    address public constant REGISTRY = address(0x2d46d1ED4eC91593889f106b0a3aF1BF38a4458d);

    uint256 public constant REQUIRED_SAMPLES = 4;
    uint256 public constant BPS_DENOMINATOR = 10_000;
    uint256 public constant CRITICAL_RATIO_BPS = 10_000;
    uint256 public constant WARNING_RATIO_BPS = 10_500;
    uint256 public constant MAX_ATTESTATION_AGE_BLOCKS = 120;
    uint256 public constant RATIO_DROP_BPS = 500;
    uint256 public constant LIABILITY_SPIKE_BPS = 1_000;
    uint256 public constant RESERVE_OUTFLOW_BPS = 1_000;

    uint256 public constant REASON_UNDERBACKED = 1 << 0;
    uint256 public constant REASON_BUFFER_BREACH = 1 << 1;
    uint256 public constant REASON_RESERVE_STALE = 1 << 2;
    uint256 public constant REASON_LIABILITY_STALE = 1 << 3;
    uint256 public constant REASON_RATIO_DROP = 1 << 4;
    uint256 public constant REASON_LIABILITY_SPIKE = 1 << 5;
    uint256 public constant REASON_RESERVE_OUTFLOW = 1 << 6;

    uint8 public constant SEVERITY_NONE = 0;
    uint8 public constant SEVERITY_WARNING = 1;
    uint8 public constant SEVERITY_HIGH = 2;
    uint8 public constant SEVERITY_CRITICAL = 3;

    uint8 internal constant STATUS_OK = 0;
    uint8 internal constant STATUS_REGISTRY_INACTIVE = 1;
    uint8 internal constant STATUS_ATTESTATION_MISSING = 2;
    uint8 internal constant STATUS_ATTESTATION_CALL_FAILED = 3;
    uint8 internal constant STATUS_INVALID_ATTESTATION = 4;

    struct CollectOutput {
        bytes32 environmentId;
        address reserveAttestation;
        address liabilityAttestation;
        uint8 status;
        uint256 totalReserves;
        uint256 totalLiabilities;
        uint256 reserveUpdatedAt;
        uint256 liabilityUpdatedAt;
        uint256 onchainReserveBalance;
        uint256 reserveRatioBps;
        uint256 observedBlockNumber;
    }

    function collect() external view returns (bytes memory) {
        if (REGISTRY.code.length == 0) return _status(bytes32(0), address(0), address(0), STATUS_REGISTRY_INACTIVE);

        IProofOfReservesRiskEnvironmentRegistryView registry = IProofOfReservesRiskEnvironmentRegistryView(REGISTRY);
        bytes32 environmentId = registry.environmentId();
        address reserveAttestation = registry.reserveAttestation();
        address liabilityAttestation = registry.liabilityAttestation();
        if (!registry.active()) {
            return _status(environmentId, reserveAttestation, liabilityAttestation, STATUS_REGISTRY_INACTIVE);
        }
        if (reserveAttestation.code.length == 0 || liabilityAttestation.code.length == 0) {
            return _status(environmentId, reserveAttestation, liabilityAttestation, STATUS_ATTESTATION_MISSING);
        }

        try IReserveAttestation(reserveAttestation).totalReserves() returns (uint256 totalReserves) {
            try IReserveAttestation(reserveAttestation).updatedAt() returns (uint256 reserveUpdatedAt) {
                try ILiabilityAttestation(liabilityAttestation).totalLiabilities() returns (uint256 totalLiabilities) {
                    try ILiabilityAttestation(liabilityAttestation).updatedAt() returns (uint256 liabilityUpdatedAt) {
                        uint256 onchainReserveBalance =
                            _onchainReserveBalance(registry.reserveToken(), registry.reserveWallet());
                        if (totalLiabilities == 0 || reserveUpdatedAt == 0 || liabilityUpdatedAt == 0) {
                            return _status(
                                environmentId, reserveAttestation, liabilityAttestation, STATUS_INVALID_ATTESTATION
                            );
                        }
                        uint256 reserveRatioBps = totalReserves * BPS_DENOMINATOR / totalLiabilities;
                        return abi.encode(
                            CollectOutput({
                                environmentId: environmentId,
                                reserveAttestation: reserveAttestation,
                                liabilityAttestation: liabilityAttestation,
                                status: STATUS_OK,
                                totalReserves: totalReserves,
                                totalLiabilities: totalLiabilities,
                                reserveUpdatedAt: reserveUpdatedAt,
                                liabilityUpdatedAt: liabilityUpdatedAt,
                                onchainReserveBalance: onchainReserveBalance,
                                reserveRatioBps: reserveRatioBps,
                                observedBlockNumber: block.number
                            })
                        );
                    } catch {
                        return _status(
                            environmentId, reserveAttestation, liabilityAttestation, STATUS_ATTESTATION_CALL_FAILED
                        );
                    }
                } catch {
                    return
                        _status(environmentId, reserveAttestation, liabilityAttestation, STATUS_ATTESTATION_CALL_FAILED);
                }
            } catch {
                return _status(environmentId, reserveAttestation, liabilityAttestation, STATUS_ATTESTATION_CALL_FAILED);
            }
        } catch {
            return _status(environmentId, reserveAttestation, liabilityAttestation, STATUS_ATTESTATION_CALL_FAILED);
        }
    }

    function shouldRespond(bytes[] calldata data) external pure returns (bool, bytes memory) {
        if (data.length < REQUIRED_SAMPLES) return (false, bytes(""));
        if (!_validWindow(data)) return (false, bytes(""));

        CollectOutput memory latest = abi.decode(data[0], (CollectOutput));
        CollectOutput memory oldest = abi.decode(data[data.length - 1], (CollectOutput));

        uint256 reasonBitmap = _currentReasons(latest) | _trendReasons(latest, oldest);
        uint8 severity = _severity(reasonBitmap, latest.reserveRatioBps);
        if (severity == SEVERITY_NONE) return (false, bytes(""));

        return (true, abi.encode(severity, latest.reserveRatioBps, reasonBitmap, latest.observedBlockNumber));
    }

    function _status(bytes32 environmentId, address reserveAttestation, address liabilityAttestation, uint8 status)
        internal
        view
        returns (bytes memory)
    {
        return abi.encode(
            CollectOutput({
                environmentId: environmentId,
                reserveAttestation: reserveAttestation,
                liabilityAttestation: liabilityAttestation,
                status: status,
                totalReserves: 0,
                totalLiabilities: 0,
                reserveUpdatedAt: 0,
                liabilityUpdatedAt: 0,
                onchainReserveBalance: 0,
                reserveRatioBps: 0,
                observedBlockNumber: block.number
            })
        );
    }

    function _onchainReserveBalance(address token, address wallet) internal view returns (uint256) {
        if (token == address(0) || wallet == address(0) || token.code.length == 0) return 0;
        try IERC20Like(token).balanceOf(wallet) returns (uint256 balance) {
            return balance;
        } catch {
            return 0;
        }
    }

    function _validWindow(bytes[] calldata data) internal pure returns (bool) {
        CollectOutput memory previous = abi.decode(data[0], (CollectOutput));
        if (previous.status != STATUS_OK) return false;

        for (uint256 i = 1; i < data.length; i++) {
            CollectOutput memory current = abi.decode(data[i], (CollectOutput));
            if (current.status != STATUS_OK) return false;
            if (current.environmentId != previous.environmentId) return false;
            if (current.reserveAttestation != previous.reserveAttestation) return false;
            if (current.liabilityAttestation != previous.liabilityAttestation) return false;
            if (previous.observedBlockNumber != current.observedBlockNumber + 1) return false;
            previous = current;
        }

        return true;
    }

    function _currentReasons(CollectOutput memory latest) internal pure returns (uint256 reasonBitmap) {
        if (latest.reserveRatioBps < CRITICAL_RATIO_BPS) reasonBitmap |= REASON_UNDERBACKED;
        if (latest.reserveRatioBps < WARNING_RATIO_BPS) reasonBitmap |= REASON_BUFFER_BREACH;
        if (latest.observedBlockNumber > latest.reserveUpdatedAt + MAX_ATTESTATION_AGE_BLOCKS) {
            reasonBitmap |= REASON_RESERVE_STALE;
        }
        if (latest.observedBlockNumber > latest.liabilityUpdatedAt + MAX_ATTESTATION_AGE_BLOCKS) {
            reasonBitmap |= REASON_LIABILITY_STALE;
        }
    }

    function _trendReasons(CollectOutput memory latest, CollectOutput memory oldest)
        internal
        pure
        returns (uint256 reasonBitmap)
    {
        if (oldest.reserveRatioBps > latest.reserveRatioBps) {
            uint256 ratioDrop = oldest.reserveRatioBps - latest.reserveRatioBps;
            if (ratioDrop >= RATIO_DROP_BPS) reasonBitmap |= REASON_RATIO_DROP;
        }
        if (latest.totalLiabilities > oldest.totalLiabilities) {
            uint256 liabilityIncrease = latest.totalLiabilities - oldest.totalLiabilities;
            if (liabilityIncrease * BPS_DENOMINATOR >= oldest.totalLiabilities * LIABILITY_SPIKE_BPS) {
                reasonBitmap |= REASON_LIABILITY_SPIKE;
            }
        }
        if (oldest.totalReserves > latest.totalReserves) {
            uint256 reserveDrop = oldest.totalReserves - latest.totalReserves;
            if (reserveDrop * BPS_DENOMINATOR >= oldest.totalReserves * RESERVE_OUTFLOW_BPS) {
                reasonBitmap |= REASON_RESERVE_OUTFLOW;
            }
        }
    }

    function _severity(uint256 reasonBitmap, uint256 reserveRatioBps) internal pure returns (uint8) {
        if (reasonBitmap == 0) return SEVERITY_NONE;
        if ((reasonBitmap & REASON_UNDERBACKED) != 0) return SEVERITY_CRITICAL;
        if ((reasonBitmap & (REASON_RATIO_DROP | REASON_LIABILITY_SPIKE | REASON_RESERVE_OUTFLOW)) != 0) {
            return reserveRatioBps < WARNING_RATIO_BPS ? SEVERITY_HIGH : SEVERITY_WARNING;
        }
        if ((reasonBitmap & (REASON_RESERVE_STALE | REASON_LIABILITY_STALE)) != 0) return SEVERITY_WARNING;
        return SEVERITY_WARNING;
    }
}
