// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

contract RewardToken is ERC20, Ownable {

    uint256 public constant MAX_SUPPLY = 100_000_000 * 1e18; // 100M tokens

    mapping(address => bool) public isAllowedMinter;

    event MinterUpdated(address indexed minter, bool allowed);
    event Minted(address indexed to, uint256 amount);

    modifier onlyMinter() {
        require(isAllowedMinter[msg.sender], "Not a minter");
        _;
    }

    constructor() ERC20("Reward Token", "RWT") Ownable(msg.sender) {}

    function setMinter(address minter, bool allowed) external onlyOwner {
        isAllowedMinter[minter] = allowed;
        emit MinterUpdated(minter, allowed);
    }

    function mint(address to, uint256 amount) external onlyMinter {
        require(totalSupply() + amount <= MAX_SUPPLY, "Exceeds max supply");
        _mint(to, amount);
        emit Minted(to, amount);
    }
}