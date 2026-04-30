// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../src/ProofOfReservesRiskEnvironmentRegistry.sol";
import "../src/ProofOfReservesRiskResponse.sol";
import "../src/ProofOfReservesRiskTrap.sol";
import "../src/mocks/MockToken.sol";
import "../src/mocks/ProofOfReservesAttestationMock.sol";

interface Vm {
    function etch(address target, bytes calldata newRuntimeBytecode) external;
    function prank(address sender) external;
    function roll(uint256 blockNumber) external;
}

contract TestBase {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address internal constant REGISTRY = address(0x2d46d1ED4eC91593889f106b0a3aF1BF38a4458d);
    address internal constant RESERVE = address(0x0000000000000000000000000000000000004001);
    address internal constant LIABILITY = address(0x0000000000000000000000000000000000004002);
    address internal constant TOKEN = address(0x0000000000000000000000000000000000004003);
    address internal constant RESERVE_WALLET = address(0x0000000000000000000000000000000000005001);
    address internal constant DROSERA = address(0x000000000000000000000000000000000000d0A0);

    function assertTrue(bool value, string memory reason) internal pure {
        require(value, reason);
    }

    function assertFalse(bool value, string memory reason) internal pure {
        require(!value, reason);
    }

    function assertEq(uint256 a, uint256 b, string memory reason) internal pure {
        require(a == b, reason);
    }

    function assertEq(uint8 a, uint8 b, string memory reason) internal pure {
        require(a == b, reason);
    }

    function _deploy()
        internal
        returns (
            ProofOfReservesRiskTrap trap,
            ProofOfReservesRiskResponse response,
            ReserveAttestationMock reserve,
            LiabilityAttestationMock liability,
            MockToken token
        )
    {
        vm.roll(1_000);
        ProofOfReservesRiskEnvironmentRegistry registryImpl = new ProofOfReservesRiskEnvironmentRegistry(
            keccak256("unused"), address(0x1), address(0x2), address(0), address(0), address(0x3), false
        );
        ReserveAttestationMock reserveImpl = new ReserveAttestationMock();
        LiabilityAttestationMock liabilityImpl = new LiabilityAttestationMock();
        MockToken tokenImpl = new MockToken();

        vm.etch(REGISTRY, address(registryImpl).code);
        vm.etch(RESERVE, address(reserveImpl).code);
        vm.etch(LIABILITY, address(liabilityImpl).code);
        vm.etch(TOKEN, address(tokenImpl).code);

        reserve = ReserveAttestationMock(RESERVE);
        liability = LiabilityAttestationMock(LIABILITY);
        token = MockToken(TOKEN);
        response = new ProofOfReservesRiskResponse(REGISTRY);
        ProofOfReservesRiskEnvironmentRegistry(REGISTRY)
            .setConfig(
                keccak256("proof-of-reserves-risk-trap-hoodi"),
                RESERVE,
                LIABILITY,
                TOKEN,
                RESERVE_WALLET,
                address(response),
                true
            );

        reserve.setTotalReserves(1_200_000 ether);
        liability.setTotalLiabilities(1_000_000 ether);
        token.mint(RESERVE_WALLET, 1_200_000 ether);
        trap = new ProofOfReservesRiskTrap();
    }

    function _samples(
        ProofOfReservesRiskTrap trap,
        ReserveAttestationMock reserve,
        LiabilityAttestationMock liability,
        MockToken token,
        uint256 mode
    ) internal returns (bytes[] memory data) {
        data = new bytes[](4);
        data[3] = trap.collect();
        vm.roll(block.number + 1);
        data[2] = trap.collect();
        vm.roll(block.number + 1);
        data[1] = trap.collect();
        vm.roll(block.number + 1);

        if (mode == 1) {
            reserve.setTotalReserves(850_000 ether);
            liability.setTotalLiabilities(1_150_000 ether);
            token.burn(RESERVE_WALLET, 350_000 ether);
        } else if (mode == 2) {
            reserve.setStaleTotalReserves(1_200_000 ether, block.number - 121);
        }

        data[0] = trap.collect();
    }
}

contract TrapLifecycleTest is TestBase {
    function testCollectDecodesHealthyState() public {
        (ProofOfReservesRiskTrap trap,,,,) = _deploy();
        ProofOfReservesRiskTrap.CollectOutput memory out =
            abi.decode(trap.collect(), (ProofOfReservesRiskTrap.CollectOutput));
        assertEq(out.totalReserves, 1_200_000 ether, "reserves encoded");
        assertEq(out.totalLiabilities, 1_000_000 ether, "liabilities encoded");
        assertEq(out.reserveRatioBps, 12_000, "ratio encoded");
    }

    function testShouldRespondFalseOnHealthyWindow() public {
        (
            ProofOfReservesRiskTrap trap,,
            ReserveAttestationMock reserve,
            LiabilityAttestationMock liability,
            MockToken token
        ) = _deploy();
        (bool ok,) = trap.shouldRespond(_samples(trap, reserve, liability, token, 0));
        assertFalse(ok, "healthy window must not trigger");
    }

    function testShouldRespondTrueWithCompactPayload() public {
        (
            ProofOfReservesRiskTrap trap,,
            ReserveAttestationMock reserve,
            LiabilityAttestationMock liability,
            MockToken token
        ) = _deploy();
        (bool ok, bytes memory payload) = trap.shouldRespond(_samples(trap, reserve, liability, token, 1));
        assertTrue(ok, "underbacked PoR risk must trigger");

        (uint8 severity, uint256 reserveRatioBps, uint256 reasonBitmap, uint256 observedBlockNumber) =
            abi.decode(payload, (uint8, uint256, uint256, uint256));
        assertEq(uint256(severity), uint256(trap.SEVERITY_CRITICAL()), "critical severity");
        assertEq(reserveRatioBps, 7_391, "reserve ratio");
        assertTrue((reasonBitmap & trap.REASON_UNDERBACKED()) != 0, "underbacked reason");
        assertTrue((reasonBitmap & trap.REASON_RATIO_DROP()) != 0, "ratio drop reason");
        assertTrue((reasonBitmap & trap.REASON_LIABILITY_SPIKE()) != 0, "liability spike reason");
        assertTrue((reasonBitmap & trap.REASON_RESERVE_OUTFLOW()) != 0, "reserve outflow reason");
        assertEq(observedBlockNumber, block.number, "block number payload");
    }

    function testShouldRespondTrueOnStaleReserveAttestation() public {
        (
            ProofOfReservesRiskTrap trap,,
            ReserveAttestationMock reserve,
            LiabilityAttestationMock liability,
            MockToken token
        ) = _deploy();
        (bool ok, bytes memory payload) = trap.shouldRespond(_samples(trap, reserve, liability, token, 2));
        assertTrue(ok, "stale reserve attestation must trigger");
        (uint8 severity,, uint256 reasonBitmap,) = abi.decode(payload, (uint8, uint256, uint256, uint256));
        assertEq(uint256(severity), uint256(trap.SEVERITY_WARNING()), "warning severity");
        assertTrue((reasonBitmap & trap.REASON_RESERVE_STALE()) != 0, "reserve stale reason");
    }

    function testShouldRespondFalseOnGappedWindow() public {
        (
            ProofOfReservesRiskTrap trap,,
            ReserveAttestationMock reserve,
            LiabilityAttestationMock liability,
            MockToken token
        ) = _deploy();
        bytes[] memory data = new bytes[](4);
        data[3] = trap.collect();
        vm.roll(block.number + 2);
        data[2] = trap.collect();
        vm.roll(block.number + 1);
        data[1] = trap.collect();
        vm.roll(block.number + 1);
        reserve.setTotalReserves(850_000 ether);
        liability.setTotalLiabilities(1_150_000 ether);
        token.burn(RESERVE_WALLET, 350_000 ether);
        data[0] = trap.collect();

        (bool ok,) = trap.shouldRespond(data);
        assertFalse(ok, "gapped window must not trigger");
    }

    function testShouldRespondFalseOnReversedWindow() public {
        (
            ProofOfReservesRiskTrap trap,,
            ReserveAttestationMock reserve,
            LiabilityAttestationMock liability,
            MockToken token
        ) = _deploy();
        bytes[] memory contiguous = _samples(trap, reserve, liability, token, 1);
        bytes[] memory reversed = new bytes[](4);
        for (uint256 i = 0; i < contiguous.length; i++) {
            reversed[i] = contiguous[contiguous.length - 1 - i];
        }

        (bool ok,) = trap.shouldRespond(reversed);
        assertFalse(ok, "oldest-first window must not trigger");
    }
}

contract ResponseAuthorizationTest is TestBase {
    function testOnlyDroseraCanHandlePoRRisk() public {
        (, ProofOfReservesRiskResponse response,,,) = _deploy();
        bool reverted;
        try response.handlePoRRisk(3, 7_391, 1, block.number) {}
        catch {
            reverted = true;
        }
        assertTrue(reverted, "non-Drosera caller must revert");
    }

    function testDroseraCanHandlePoRRisk() public {
        (, ProofOfReservesRiskResponse response,,,) = _deploy();
        vm.prank(DROSERA);
        response.handlePoRRisk(3, 7_391, 1, block.number);
        assertEq(uint256(response.lastSeverity()), 3, "severity stored");
        assertEq(response.lastReserveRatioBps(), 7_391, "ratio stored");
    }
}
