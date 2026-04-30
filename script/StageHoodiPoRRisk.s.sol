// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../src/mocks/MockToken.sol";
import "../src/mocks/ProofOfReservesAttestationMock.sol";

interface VmScript {
    function startBroadcast() external;
    function stopBroadcast() external;
}

contract StageHoodiPoRRisk {
    VmScript internal constant vm = VmScript(address(uint160(uint256(keccak256("hevm cheat code")))));

    function run(address reserve, address liability, address token, address reserveWallet) external {
        vm.startBroadcast();
        ReserveAttestationMock(reserve).setTotalReserves(850_000 ether);
        LiabilityAttestationMock(liability).setTotalLiabilities(1_150_000 ether);
        MockToken(token).burn(reserveWallet, 350_000 ether);
        vm.stopBroadcast();
    }
}
