// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract ProofOfReservesRiskEnvironmentRegistry {
    address public owner;
    bytes32 public environmentId;
    address public reserveAttestation;
    address public liabilityAttestation;
    address public reserveToken;
    address public reserveWallet;
    address public responseExecutor;
    bool public active;

    event RegistryConfigured(
        bytes32 indexed environmentId,
        address indexed reserveAttestation,
        address indexed liabilityAttestation,
        address reserveToken,
        address reserveWallet,
        address responseExecutor,
        bool active
    );

    error NotOwner();
    error ZeroAddress();

    constructor(
        bytes32 environmentId_,
        address reserveAttestation_,
        address liabilityAttestation_,
        address reserveToken_,
        address reserveWallet_,
        address responseExecutor_,
        bool active_
    ) {
        owner = msg.sender;
        _setConfig(
            environmentId_,
            reserveAttestation_,
            liabilityAttestation_,
            reserveToken_,
            reserveWallet_,
            responseExecutor_,
            active_
        );
    }

    function setConfig(
        bytes32 environmentId_,
        address reserveAttestation_,
        address liabilityAttestation_,
        address reserveToken_,
        address reserveWallet_,
        address responseExecutor_,
        bool active_
    ) external {
        if (owner == address(0)) {
            owner = msg.sender;
        } else if (msg.sender != owner) {
            revert NotOwner();
        }
        _setConfig(
            environmentId_,
            reserveAttestation_,
            liabilityAttestation_,
            reserveToken_,
            reserveWallet_,
            responseExecutor_,
            active_
        );
    }

    function _setConfig(
        bytes32 environmentId_,
        address reserveAttestation_,
        address liabilityAttestation_,
        address reserveToken_,
        address reserveWallet_,
        address responseExecutor_,
        bool active_
    ) internal {
        if (reserveAttestation_ == address(0) || liabilityAttestation_ == address(0) || responseExecutor_ == address(0))
        {
            revert ZeroAddress();
        }
        environmentId = environmentId_;
        reserveAttestation = reserveAttestation_;
        liabilityAttestation = liabilityAttestation_;
        reserveToken = reserveToken_;
        reserveWallet = reserveWallet_;
        responseExecutor = responseExecutor_;
        active = active_;
        emit RegistryConfigured(
            environmentId_,
            reserveAttestation_,
            liabilityAttestation_,
            reserveToken_,
            reserveWallet_,
            responseExecutor_,
            active_
        );
    }
}
