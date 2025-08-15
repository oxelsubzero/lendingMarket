// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract LendingPool is Ownable {
    struct Asset {
        uint256 totalBorrowerDeposits; // collateral deposits
        uint256 totalLPDeposits;       // LP deposits (in asset)
        uint256 lpTokenSupply;        // LP tokens issued
        uint256 totalOwned;            // total borrowed + interest
        uint256 interestRate;          // scaled by 1e18
        uint256 index;          // scaled by 1e18
        uint256 collateralFactor;      // scaled by 1e18
        uint256 lastUpdated;     // timestamp of last update
        bool isActive;
    }

    struct BorrowBalance {
        uint256 principal;
        uint256 interestIndex; // scaled by 1e18
    }

    mapping(address => Asset) public assets;
    mapping(address => mapping(address => uint256)) public userBalances; // user -> asset -> collateral
    mapping(address => mapping(address => BorrowBalance)) public userBorrowBalances;
    mapping(address => mapping(address => uint256)) public lpTokenBalances; // user -> asset -> lp token balance

    mapping(address => mapping(address => bool)) public userDepositAsset; // user -> asset -> bool (collateral or LP)
    mapping(address => address[]) public userCollateralAssets; // user -> list of assets
    mapping(address => mapping(address => bool)) public userBorrowAsset;
    mapping(address => address[]) public userBorrowedAssets; // user -> list of LP tokens

    uint256 public constant MIN_LP_SUPPLY = 1e6; // e.g. 1 USDC min

    constructor() Ownable(msg.sender) {}

    modifier onlyActiveAsset(address asset) {
        require(assets[asset].isActive, "Asset not active");
        _;
    }

    function depositCollateral(address asset, uint256 amount) external onlyActiveAsset(asset) {
        require(amount > 0, "Deposit > 0");
        IERC20(asset).transferFrom(msg.sender, address(this), amount);

        userBalances[msg.sender][asset] += amount;
        assets[asset].totalBorrowerDeposits += amount;
        addCollateralAssetForUser(msg.sender, asset);
    }


    function withdrawCollateral(address asset, uint256 amount) external onlyActiveAsset(asset) {
        require(amount > 0 && userBalances[msg.sender][asset] >= amount, "Invalid amount");

        userBalances[msg.sender][asset] -= amount;
        assets[asset].totalBorrowerDeposits -= amount;

        if (userBalances[msg.sender][asset] == 0) {
            removeAssetForUser(msg.sender, asset, true);
        }

        IERC20(asset).transfer(msg.sender, amount);
    }

    function borrow(address asset, uint256 amount) external onlyActiveAsset(asset) {
        updateInterest(asset);
        require(amount > 0, "Borrow > 0");
        // todo check health factor

        Asset storage assetData = assets[asset];

        require(assetData.totalLPDeposits - assetData.totalOwned >= amount, "Insufficient liquidity");
        assetData.totalOwned += amount;

        uint256 principal = userBorrowBalances[msg.sender][asset].principal;
        uint256 lastIndex = userBorrowBalances[msg.sender][asset].interestIndex;

        uint256 interest = (principal * (assetData.index - lastIndex)) / 1e18;

        userBorrowBalances[msg.sender][asset].principal += amount + interest;
        userBorrowBalances[msg.sender][asset].interestIndex = assetData.index; // reset interest index

        addBorrowedAssetForUser(msg.sender, asset);
        IERC20(asset).transfer(msg.sender, amount);
    }


    function amountOwned(address user, address asset) public view returns (uint256 debt) {
        BorrowBalance memory userBalance = userBorrowBalances[user][asset];
        Asset memory assetData = assets[asset];

        if (userBalance.principal == 0 || userBalance.interestIndex == 0) {
            return 0;
        }

        debt = userBalance.principal * assetData.index / userBalance.interestIndex;
    }


    function repay(address asset, uint256 amount) external onlyActiveAsset(asset) {
        updateInterest(asset);
        require(amount > 0, "Repay > 0");

        BorrowBalance storage balance = userBorrowBalances[msg.sender][asset];
        Asset storage assetData = assets[asset];

        uint256 debt = amountOwned(msg.sender, asset);
        require(debt >= amount, "Insufficient debt");

        

        // Update borrower's principal
        balance.principal = debt - amount;
        balance.interestIndex = assetData.index;

        assetData.totalOwned -= amount;

        // If fully repaid, remove asset from user's borrowed list
        if (balance.principal == 0) {
            removeAssetForUser(msg.sender, asset, false); // you need to implement this
        }

        // Transfer repayment from user to pool
        IERC20(asset).transferFrom(msg.sender, address(this), amount);
    }


    function supplyLiquidity(address asset, uint256 amount) external onlyActiveAsset(asset) {
        require(amount >= MIN_LP_SUPPLY, "Supply too low");

        IERC20(asset).transferFrom(msg.sender, address(this), amount);

        uint256 shares = amount * 1e18 / exchangeRate(asset);
        lpTokenBalances[msg.sender][asset] += shares;
        assets[asset].totalLPDeposits += amount;
        assets[asset].lpTokenSupply += shares;
    }

    function withdrawLiquidity(address asset, uint256 shares) external onlyActiveAsset(asset) {
        require(shares > 0 && lpTokenBalances[msg.sender][asset] >= shares, "Invalid shares");

        uint256 amount = (shares * exchangeRate(asset)) / 1e18;
        require(assets[asset].totalLPDeposits - assets[asset].totalOwned >= amount, "Insufficient liquidity");

        lpTokenBalances[msg.sender][asset] -= shares;
        assets[asset].totalLPDeposits -= amount;
        assets[asset].lpTokenSupply -= shares;

        IERC20(asset).transfer(msg.sender, amount);
    }

    function exchangeRate(address assetAddr) public view returns (uint256) {
        Asset memory assetData = assets[assetAddr];
        if (assetData.lpTokenSupply == 0) {
            return 1e18; // 1:1 exchange
        }
        return (assetData.totalLPDeposits * 1e18) / assetData.lpTokenSupply;
    }

    function addAsset(address asset, uint256 interestRate, uint256 collateralFactor) external onlyOwner {
        assets[asset] = Asset({
            totalBorrowerDeposits: 0,
            totalLPDeposits: 0,
            lpTokenSupply: 0,
            totalOwned: 0,
            interestRate: interestRate,
            index: 1e18,
            collateralFactor: collateralFactor,
            lastUpdated: block.timestamp,
            isActive: true
        });
    }

    function addCollateralAssetForUser(address user, address asset) internal {
        if (!userDepositAsset[user][asset]) {
            userCollateralAssets[user].push(asset);
            userDepositAsset[user][asset] = true;
        }
    }

    function addBorrowedAssetForUser(address user, address asset) internal {
        if (!userBorrowAsset[user][asset]) {
            userBorrowedAssets[user].push(asset);
            userBorrowAsset[user][asset] = true;
        }
    }

    function removeAssetForUser(address user, address asset, bool collateral) internal {
        if (collateral) {
            userDepositAsset[user][asset] = false;
            for (uint256 i = 0; i < userCollateralAssets[user].length; i++) {
                if (userCollateralAssets[user][i] == asset) {
                    userCollateralAssets[user][i] = userCollateralAssets[user][userCollateralAssets[user].length - 1];
                    userCollateralAssets[user].pop();
                    break;
                }
            }
        } else {
            userBorrowAsset[user][asset] = false;
            for (uint256 i = 0; i < userBorrowedAssets[user].length; i++) {
                if (userBorrowedAssets[user][i] == asset) {
                    userBorrowedAssets[user][i] = userBorrowedAssets[user][userBorrowedAssets[user].length - 1];
                    userBorrowedAssets[user].pop();
                    break;
                }
            }
        }
    }

    function updateInterest(address asset) public {
        Asset storage a = assets[asset];
        uint256 lastUpdate = a.lastUpdated;
        if (lastUpdate == block.timestamp) return;

        uint256 timeElapsed = block.timestamp - lastUpdate;
        if (timeElapsed > 0) {
            // interestRate scaled by 1e18 per year
            uint256 ratePerSecond = a.interestRate / 365 days;
            uint256 interestFactor = ratePerSecond * timeElapsed; // scaled 1e18

            // Grow index
            uint256 newIndex = (a.index * (1e18 + interestFactor)) / 1e18;

            // Scale total borrows in the pool the same way
            a.totalOwned = (a.totalOwned * newIndex) / a.index;

            // Store new values
            a.index = newIndex;
            a.lastUpdated = block.timestamp;
        }
    }

    function getHypotheticalPositionValue(
        address user,
        address redeemToken,
        uint256 redeemAmount,
        address borrowToken,
        uint256 borrowAmount
    ) internal view returns (uint256 totalCollateral, uint256 totalDebt) {
        address[] memory collateralAssets = userCollateralAssets[user];
        address[] memory borrowedAssets = userBorrowedAssets[user];

        // Sum up collateral
        for (uint256 i = 0; i < collateralAssets.length; i++) {

            uint256 value = getValueUSD(collateralAssets[i], userBalances[user][collateralAssets[i]]);
            totalCollateral += value * assets[collateralAssets[i]].collateralFactor;
        }

        // Subtract hypothetical redemption
        if (redeemAmount > 0) {
            totalCollateral -= getValueUSD(redeemToken, redeemAmount);
        }

        // Sum up existing debt
        for (uint256 j = 0; j < borrowedAssets.length; j++) {
            totalDebt += getValueUSD(
                borrowedAssets[j],
                amountOwned(user, borrowedAssets[j])
            );
        }

        // Add hypothetical borrow
        if (borrowAmount > 0) {
            totalDebt += getValueUSD(borrowToken, borrowAmount);
        }
    }

    function isPositionSafe(address user, address borrowToken, uint256 borrowAmount, address redeemToken, uint256 redeemAmount) internal view returns (bool) {
        (uint256 totalCollateral, uint256 totalDebt) = getHypotheticalPositionValue(
            user,
            redeemToken,
            redeemAmount,
            borrowToken,
            borrowAmount
        );

        // Check if collateral is sufficient to cover debt
        return totalCollateral >= totalDebt;
    }

    function getValueUSD(address asset, uint256 amount) internal view returns (uint256) {
        uint256 price = oracle.getAssetPrice(asset);
        return (amount * price) / 1e18;
    }


}
