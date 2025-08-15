// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/rewardToken.sol";

contract RewardTokenTest is Test {
    RewardToken token;
    address owner = address(this); // default in Foundry tests
    address alice = address(0x1);
    address bob   = address(0x2);

    function setUp() public {
        token = new RewardToken();
    }

    function testDeployment() public {
        assertEq(token.name(), "Reward Token");
        assertEq(token.symbol(), "RWT");
        assertEq(token.totalSupply(), 0);
        assertEq(token.owner(), owner);
    }

    function testOnlyOwnerCanSetMinter() public {
        // Owner can authorize Alice
        token.setMinter(alice, true);
        assertTrue(token.isAllowedMinter(alice));

        // Non-owner (Bob) cannot authorize
        vm.prank(bob);
        vm.expectRevert();
        token.setMinter(bob, true);
    }

    function testOnlyMinterCanMint() public {
        // Alice is not a minter yet
        vm.prank(alice);
        vm.expectRevert("Not a minter");
        token.mint(alice, 100e18);

        // Authorize Alice
        token.setMinter(alice, true);

        // Alice can now mint
        vm.prank(alice);
        token.mint(alice, 100e18);
        assertEq(token.balanceOf(alice), 100e18);
        assertEq(token.totalSupply(), 100e18);
    }

    function testCannotExceedMaxSupply() public {
        token.setMinter(alice, true);

        // Mint max supply in one go
        vm.startPrank(alice);
        token.mint(alice, token.MAX_SUPPLY());
        assertEq(token.totalSupply(), token.MAX_SUPPLY());

        // Try minting 1 more token → should fail
        vm.expectRevert("Exceeds max supply");
        token.mint(alice, 1);
        vm.stopPrank();
    }

    /*function testEventsEmitted() public {
        token.setMinter(alice, true);
        vm.expectEmit(true, true, false, true);
        emit RewardToken.Minted(alice, 50e18);

        vm.prank(alice);
        token.mint(alice, 50e18);
    }*/
}
