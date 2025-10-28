// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {AggregatorV3Interface} from "@chainlink/contracts/interfaces/AggregatorV3Interface.sol";

contract Main {
    AggregatorV3Interface public priceFeed;

    // base test sepolia
    address public btcUsdPriceFeed = 0x0FB99723Aee6f420beAD13e6bBB79b7E6F034298;
    address public ethUsdPriceFeed = 0x4aDC67696bA383F43DD60A9e78F2C97Fbbfc7cb1;
    address public linkUsdPriceFeed =
        0xb113F5A928BCfF189C998ab20d753a47F9dE5A61;
    address public daiUsdPriceFeed = 0xD1092a65338d049DB68D7Be6bD89d17a0929945e;

    function getPrice(address priceFeedAddress) public returns (uint256) {
        priceFeed = AggregatorV3Interface(priceFeedAddress);

        (, int256 price, , , ) = AggregatorV3Interface(priceFeedAddress)
            .latestRoundData();
        return uint256(price);
    }
}
