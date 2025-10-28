// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Script} from "forge-std/Script.sol";
import {Main} from "../src/Main.sol";
import {console2} from "forge-std/console2.sol";

contract DeployerScript is Script {
    address mainContractAddress = 0xc20682fc223EaBab9C034a4bca59E2763b0EBa79;

    function run() public returns (Main) {
        vm.startBroadcast();
        // Main main = new Main();
        // console2.log("Main contract deployed at:", address(main));
        Main main = Main(mainContractAddress);

        // getting all prices
        uint256 btcPrice = main.getPrice(main.btcUsdPriceFeed());
        uint256 ethPrice = main.getPrice(main.ethUsdPriceFeed());
        uint256 linkPrice = main.getPrice(main.linkUsdPriceFeed());
        uint256 daiPrice = main.getPrice(main.daiUsdPriceFeed());
        console2.log("BTC Price:", btcPrice);
        console2.log("ETH Price:", ethPrice);
        console2.log("LINK Price:", linkPrice);
        console2.log("DAI Price:", daiPrice);
        vm.stopBroadcast();
        return main;
    }
}
