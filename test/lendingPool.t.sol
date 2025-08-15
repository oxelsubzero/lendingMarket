pragma solidity 0.8.20;

import "forge-std/Test.sol";
import "../src/lendingPool.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockERC20 is ERC20 {
    constructor(string memory name, string memory symbol) ERC20(name, symbol) {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}


contract LendingPoolTest is Test {
    LendingPool pool;
    MockERC20 asset;
    address owner = address(this);
    address alice = address(0x1);
    address bob   = address(0x2);

    function setUp() public {
        pool = new LendingPool();
        asset = new MockERC20("Test Asset", "TST");
        asset.mint(owner, 1e9 * 1e18); // Mint 1 billion tokens to owner
        asset.approve(address(pool), type(uint256).max);
        pool.addAsset(address(asset), 5e17, 8e17); // 50% interest rate, 80% collateral factor
    }


    function depositCollateral(address user, uint256 amount, MockERC20 asset) public {
        vm.startPrank(user);
        asset.mint(user, amount); // Alice gets 100 tokens
        asset.approve(address(pool), amount);
        
        pool.depositCollateral(address(asset), amount);

        vm.stopPrank();
    }


    function supplyLiquidity(address user, uint256 amount, MockERC20 asset) public {
        vm.startPrank(user);
        asset.mint(user, amount); // User gets tokens
        asset.approve(address(pool), amount);

        pool.supplyLiquidity(address(asset), amount);

        vm.stopPrank();
    }

    function testDepositCollateral() public {

        depositCollateral(alice, 50e18, asset);

        
        (
        uint256 totalBorrowerDeposits,
        uint256 totalLPDeposits,
        uint256 lpTokenSupply,
        uint256 totalOwned,
        uint256 interestRate,
        uint256 index,
        uint256 collateralFactor,
        uint256 lastUpdated,
        bool isActive
        ) = pool.assets(address(asset));

        assertEq(pool.userBalances(alice, address(asset)), 50e18);
        assertEq(totalBorrowerDeposits, 50e18);
        assertEq(totalLPDeposits, 0);
        assertEq(lpTokenSupply, 0);
        assertEq(totalOwned, 0);
        assertEq(interestRate, 5e17);
        assertEq(collateralFactor, 8e17);
        assertEq(isActive, true);

        vm.stopPrank();
    }



    function testBorrow() public {
        
        depositCollateral(alice, 50e18, asset);
        supplyLiquidity(alice, 50e18, asset);
      
        vm.startPrank(alice);
        pool.borrow(address(asset), 20e18);

        (uint principal, uint aliceIndex) = pool.userBorrowBalances(alice, address(asset));

        assertEq(principal, 20e18);
        assertEq(aliceIndex, 1e18); // initial index

        (
        uint256 totalBorrowerDeposits,
        uint256 totalLPDeposits,
        uint256 lpTokenSupply,
        uint256 totalOwned,
        uint256 interestRate,
        uint256 index,
        uint256 collateralFactor,
        uint256 lastUpdated,
        bool isActive
        ) = pool.assets(address(asset));

        assertEq(totalBorrowerDeposits, 50e18);
        assertEq(totalLPDeposits, 50e18);
        assertEq(lpTokenSupply, 50e18 * 1e18 / pool.exchangeRate(address(asset)));
        assertEq(totalOwned, 20e18); // borrowed amount
        assertEq(interestRate, 5e17);
        assertEq(index, 1e18); // initial index
        assertEq(collateralFactor, 8e17);
        assertEq(isActive, true);

        vm.stopPrank();
    }


    function testRepay() public {
        depositCollateral(alice, 50e18, asset);
        supplyLiquidity(alice, 50e18, asset);
        vm.startPrank(alice);
        pool.borrow(address(asset), 20e18);


         (,,,uint256 owned,,,,,) = pool.assets(address(asset));

       
        assertEq(owned, 20e18);

        asset.approve(address(pool), 20e18);
        vm.warp(block.timestamp + 365 days);
        pool.repay(address(asset), 20e18);
        vm.stopPrank();

        (
        uint256 totalBorrowerDeposits,
        uint256 totalLPDeposits,
        uint256 lpTokenSupply,
        uint256 totalOwned,
        uint256 interestRate,
        uint256 index,
        uint256 collateralFactor,
        uint256 lastUpdated,
        bool isActive
        ) = pool.assets(address(asset));

        assertEq(totalBorrowerDeposits, 50e18);
        assertEq(totalLPDeposits, 50e18);
        assertEq(lpTokenSupply, 50e18 * 1e18 / pool.exchangeRate(address(asset)));
        assertEq(totalOwned, 0);
        assertEq(interestRate, 5e17);
        assertEq(collateralFactor, 8e17);
        assertEq(isActive, true);


    }

    function testSupplyLiquidity() public {

        supplyLiquidity(alice, 100e18, asset);

        assertEq(pool.lpTokenBalances(alice, address(asset)), 100e18 * 1e18 / pool.exchangeRate(address(asset)));
        (
        uint256 totalBorrowerDeposits,
        uint256 totalLPDeposits,
        uint256 lpTokenSupply,
        uint256 totalOwned,
        uint256 interestRate,
        uint256 index,
        uint256 collateralFactor,
        uint256 lastUpdated,
        bool isActive   
        ) = pool.assets(address(asset));

        assertEq(totalBorrowerDeposits, 0);
        assertEq(totalLPDeposits, 100e18);
        assertEq(lpTokenSupply, 100e18 * 1e18 / pool.exchangeRate(address(asset)));
        assertEq(totalOwned, 0);
        assertEq(interestRate, 5e17);
        assertEq(collateralFactor, 8e17);
        assertEq(isActive, true);

        vm.stopPrank();
    }


    function testwithdrawLiquidity() public {

        supplyLiquidity(alice, 200e18, asset);

        uint256 shares = pool.lpTokenBalances(alice, address(asset));
        vm.startPrank(alice);
        pool.withdrawLiquidity(address(asset), shares);
        
        assertEq(pool.lpTokenBalances(alice, address(asset)), 0);
        assertEq(asset.balanceOf(alice), 200e18); // Should get back the full amount
        
        (
        uint256 totalBorrowerDeposits,
        uint256 totalLPDeposits,
        uint256 lpTokenSupply,
        uint256 totalOwned,
        uint256 interestRate,
        uint256 index,
        uint256 collateralFactor,
        uint256 lastUpdated,
        bool isActive   
        ) = pool.assets(address(asset));

        assertEq(totalBorrowerDeposits, 0);
        assertEq(totalLPDeposits, 0);
        assertEq(lpTokenSupply, 0);
        assertEq(totalOwned, 0);
        assertEq(interestRate, 5e17);
        assertEq(collateralFactor, 8e17);
        assertEq(isActive, true);

        vm.stopPrank();
    }
}

