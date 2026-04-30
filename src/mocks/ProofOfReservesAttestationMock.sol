// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract ReserveAttestationMock {
    uint256 public totalReserves;
    uint256 public updatedAt;

    function setTotalReserves(uint256 totalReserves_) external {
        totalReserves = totalReserves_;
        updatedAt = block.number;
    }

    function setStaleTotalReserves(uint256 totalReserves_, uint256 updatedAt_) external {
        totalReserves = totalReserves_;
        updatedAt = updatedAt_;
    }
}

contract LiabilityAttestationMock {
    uint256 public totalLiabilities;
    uint256 public updatedAt;

    function setTotalLiabilities(uint256 totalLiabilities_) external {
        totalLiabilities = totalLiabilities_;
        updatedAt = block.number;
    }

    function setStaleTotalLiabilities(uint256 totalLiabilities_, uint256 updatedAt_) external {
        totalLiabilities = totalLiabilities_;
        updatedAt = updatedAt_;
    }
}
