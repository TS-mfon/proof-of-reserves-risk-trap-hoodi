// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../src/ProofOfReservesRiskEnvironmentRegistry.sol";
import "../src/ProofOfReservesRiskResponse.sol";
import "../src/mocks/MockToken.sol";
import "../src/mocks/ProofOfReservesAttestationMock.sol";

interface VmScript {
    function startBroadcast() external;
    function stopBroadcast() external;
    function addr(uint256 privateKey) external returns (address);
    function envUint(string calldata key) external returns (uint256);
}

contract DeployHoodiSimulation {
    VmScript internal constant vm = VmScript(address(uint160(uint256(keccak256("hevm cheat code")))));

    event DeploymentAddresses(
        address reserve,
        address liability,
        address token,
        address reserveWallet,
        address registry,
        address response,
        address deployer
    );

    function run() external {
        uint256 deployerKey = vm.envUint("HOODI_PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);
        vm.startBroadcast();

        ReserveAttestationMock reserve = new ReserveAttestationMock();
        LiabilityAttestationMock liability = new LiabilityAttestationMock();
        MockToken token = new MockToken();
        address reserveWallet = deployer;

        reserve.setTotalReserves(1_200_000 ether);
        liability.setTotalLiabilities(1_000_000 ether);
        token.mint(reserveWallet, 1_200_000 ether);

        ProofOfReservesRiskEnvironmentRegistry registry = new ProofOfReservesRiskEnvironmentRegistry(
            keccak256("proof-of-reserves-risk-trap-hoodi"),
            address(reserve),
            address(liability),
            address(token),
            reserveWallet,
            deployer,
            true
        );
        ProofOfReservesRiskResponse response = new ProofOfReservesRiskResponse(address(registry));
        registry.setConfig(
            keccak256("proof-of-reserves-risk-trap-hoodi"),
            address(reserve),
            address(liability),
            address(token),
            reserveWallet,
            address(response),
            true
        );

        emit DeploymentAddresses(
            address(reserve),
            address(liability),
            address(token),
            reserveWallet,
            address(registry),
            address(response),
            deployer
        );

        vm.stopBroadcast();
    }
}
