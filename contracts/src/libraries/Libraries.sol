// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title MathLib
 * @notice Safe math operations and utility functions for synthetic stocks
 */
library MathLib {
    uint256 public constant PRECISION = 1e18;
    uint256 public constant PERCENTAGE_PRECISION = 10000; // 100.00%

    error MathOverflow();
    error MathUnderflow();
    error DivisionByZero();

    /**
     * @notice Calculate percentage of a value
     * @param value The base value
     * @param percentage The percentage in basis points (10000 = 100%)
     */
    function percentageOf(
        uint256 value,
        uint256 percentage
    ) internal pure returns (uint256) {
        return (value * percentage) / PERCENTAGE_PRECISION;
    }

    /**
     * @notice Calculate what percentage one value is of another
     * @param numerator The part
     * @param denominator The whole
     */
    function percentageRatio(
        uint256 numerator,
        uint256 denominator
    ) internal pure returns (uint256) {
        if (denominator == 0) revert DivisionByZero();
        return (numerator * PERCENTAGE_PRECISION) / denominator;
    }

    /**
     * @notice Safe multiplication with precision
     */
    function mulPrecision(
        uint256 a,
        uint256 b
    ) internal pure returns (uint256) {
        return (a * b) / PRECISION;
    }

    /**
     * @notice Safe division with precision
     */
    function divPrecision(
        uint256 a,
        uint256 b
    ) internal pure returns (uint256) {
        if (b == 0) revert DivisionByZero();
        return (a * PRECISION) / b;
    }

    /**
     * @notice Get minimum of two values
     */
    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    /**
     * @notice Get maximum of two values
     */
    function max(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a : b;
    }

    /**
     * @notice Calculate weighted average
     */
    function weightedAverage(
        uint256[] memory values,
        uint256[] memory weights
    ) internal pure returns (uint256) {
        require(values.length == weights.length, "Length mismatch");

        uint256 weightedSum = 0;
        uint256 totalWeight = 0;

        for (uint256 i = 0; i < values.length; i++) {
            weightedSum += values[i] * weights[i];
            totalWeight += weights[i];
        }

        if (totalWeight == 0) revert DivisionByZero();
        return weightedSum / totalWeight;
    }

    /**
     * @notice Calculate median of an array (requires sorted input)
     */
    function median(
        uint256[] memory sortedValues
    ) internal pure returns (uint256) {
        require(sortedValues.length > 0, "Empty array");

        uint256 len = sortedValues.length;
        if (len % 2 == 1) {
            return sortedValues[len / 2];
        } else {
            return (sortedValues[len / 2 - 1] + sortedValues[len / 2]) / 2;
        }
    }

    /**
     * @notice Sort an array in ascending order (bubble sort for small arrays)
     */
    function sort(
        uint256[] memory arr
    ) internal pure returns (uint256[] memory) {
        uint256 n = arr.length;
        for (uint256 i = 0; i < n - 1; i++) {
            for (uint256 j = 0; j < n - i - 1; j++) {
                if (arr[j] > arr[j + 1]) {
                    (arr[j], arr[j + 1]) = (arr[j + 1], arr[j]);
                }
            }
        }
        return arr;
    }

    /**
     * @notice Check if absolute difference between two values exceeds threshold
     */
    function exceedsDeviation(
        uint256 value1,
        uint256 value2,
        uint256 thresholdBps
    ) internal pure returns (bool) {
        uint256 larger = max(value1, value2);
        uint256 smaller = min(value1, value2);

        if (larger == 0) return false;

        uint256 deviation = ((larger - smaller) * PERCENTAGE_PRECISION) /
            larger;
        return deviation > thresholdBps;
    }
}

/**
 * @title PriceLib
 * @notice Library for price calculations and validations
 */
library PriceLib {
    uint256 public constant PRICE_PRECISION = 1e8; // 8 decimals for prices
    uint256 public constant MAX_PRICE_STALENESS = 1 hours;
    uint256 public constant MAX_PRICE_DEVIATION_BPS = 500; // 5%

    error PriceStale(uint256 lastUpdate, uint256 maxAge);
    error PriceInvalid(uint256 price);
    error PriceDeviationTooHigh(uint256 deviation);

    struct PriceInfo {
        uint256 price;
        uint256 timestamp;
        uint256 confidence;
    }

    /**
     * @notice Validate price is not stale
     */
    function validateFreshness(
        uint256 timestamp,
        uint256 maxAge
    ) internal view {
        if (block.timestamp - timestamp > maxAge) {
            revert PriceStale(timestamp, maxAge);
        }
    }

    /**
     * @notice Validate price is within reasonable bounds
     */
    function validatePrice(uint256 price) internal pure {
        if (price == 0) revert PriceInvalid(price);
    }

    /**
     * @notice Convert price between different decimal precisions
     */
    function convertDecimals(
        uint256 price,
        uint8 fromDecimals,
        uint8 toDecimals
    ) internal pure returns (uint256) {
        if (fromDecimals == toDecimals) return price;

        if (fromDecimals > toDecimals) {
            return price / (10 ** (fromDecimals - toDecimals));
        } else {
            return price * (10 ** (toDecimals - fromDecimals));
        }
    }

    /**
     * @notice Calculate USD value of an amount given price
     */
    function calculateValue(
        uint256 amount,
        uint256 price,
        uint8 amountDecimals,
        uint8 priceDecimals
    ) internal pure returns (uint256) {
        // Result in 18 decimals
        return
            (amount * price * 1e18) /
            (10 ** amountDecimals) /
            (10 ** priceDecimals);
    }

    /**
     * @notice Calculate amount from value given price
     */
    function calculateAmount(
        uint256 valueUsd,
        uint256 price,
        uint8 amountDecimals,
        uint8 priceDecimals
    ) internal pure returns (uint256) {
        if (price == 0) return 0;
        return
            (valueUsd * (10 ** amountDecimals) * (10 ** priceDecimals)) /
            (price * 1e18);
    }
}

/**
 * @title CollateralLib
 * @notice Library for collateral calculations
 */
library CollateralLib {
    uint256 public constant MIN_COLLATERAL_RATIO = 11000; // 110%
    uint256 public constant SAFE_COLLATERAL_RATIO = 15000; // 150%
    uint256 public constant PRECISION = 10000;

    error InsufficientCollateral(uint256 required, uint256 provided);
    error CollateralRatioTooLow(uint256 ratio, uint256 minimum);

    /**
     * @notice Calculate collateral ratio
     * @param collateralValue Value of collateral in USD (18 decimals)
     * @param debtValue Value of synthetic debt in USD (18 decimals)
     * @return ratio Collateral ratio in basis points (10000 = 100%)
     */
    function calculateRatio(
        uint256 collateralValue,
        uint256 debtValue
    ) internal pure returns (uint256) {
        if (debtValue == 0) return type(uint256).max;
        return (collateralValue * PRECISION) / debtValue;
    }

    /**
     * @notice Calculate health factor
     * @return health Health factor (1e18 = 1.0, positions with < 1.0 are liquidatable)
     */
    function calculateHealthFactor(
        uint256 collateralValue,
        uint256 debtValue,
        uint256 liquidationThreshold
    ) internal pure returns (uint256) {
        if (debtValue == 0) return type(uint256).max;
        return
            (collateralValue * liquidationThreshold) / (debtValue * PRECISION);
    }

    /**
     * @notice Check if position is liquidatable
     */
    function isLiquidatable(
        uint256 collateralValue,
        uint256 debtValue,
        uint256 liquidationThreshold
    ) internal pure returns (bool) {
        uint256 health = calculateHealthFactor(
            collateralValue,
            debtValue,
            liquidationThreshold
        );
        return health < 1e18;
    }

    /**
     * @notice Calculate maximum borrowable amount
     */
    function maxBorrowable(
        uint256 collateralValue,
        uint256 currentDebt,
        uint256 minRatio
    ) internal pure returns (uint256) {
        uint256 maxDebt = (collateralValue * PRECISION) / minRatio;
        if (maxDebt <= currentDebt) return 0;
        return maxDebt - currentDebt;
    }

    /**
     * @notice Calculate required collateral for a given debt
     */
    function requiredCollateral(
        uint256 debtValue,
        uint256 minRatio
    ) internal pure returns (uint256) {
        return (debtValue * minRatio) / PRECISION;
    }

    /**
     * @notice Calculate withdrawable collateral
     */
    function withdrawableCollateral(
        uint256 collateralValue,
        uint256 debtValue,
        uint256 minRatio
    ) internal pure returns (uint256) {
        uint256 required = requiredCollateral(debtValue, minRatio);
        if (collateralValue <= required) return 0;
        return collateralValue - required;
    }
}
