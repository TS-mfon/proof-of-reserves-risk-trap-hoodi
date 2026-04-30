// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract ProofOfReservesRiskResponse {
    address public constant DROSERA_PROTOCOL = address(0x000000000000000000000000000000000000d0A0);
    address public immutable registry;
    uint256 public constant COOLDOWN_BLOCKS = 20;

    uint8 public lastSeverity;
    uint256 public lastReserveRatioBps;
    uint256 public lastReasonBitmap;
    uint256 public lastRiskBlockNumber;
    uint256 public lastHandledBlock;

    event PoRRiskHandled(uint8 severity, uint256 reserveRatioBps, uint256 reasonBitmap, uint256 blockNumber);

    error NotDrosera();
    error CooldownActive();

    constructor(address registry_) {
        registry = registry_;
    }

    function handlePoRRisk(uint8 severity, uint256 reserveRatioBps, uint256 reasonBitmap, uint256 blockNumber)
        external
    {
        if (msg.sender != DROSERA_PROTOCOL) revert NotDrosera();
        if (lastHandledBlock != 0 && block.number < lastHandledBlock + COOLDOWN_BLOCKS) revert CooldownActive();
        lastSeverity = severity;
        lastReserveRatioBps = reserveRatioBps;
        lastReasonBitmap = reasonBitmap;
        lastRiskBlockNumber = blockNumber;
        lastHandledBlock = block.number;
        emit PoRRiskHandled(severity, reserveRatioBps, reasonBitmap, blockNumber);
    }
}
