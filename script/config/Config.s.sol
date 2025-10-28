// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Script} from "forge-std/Script.sol";

// this is currently not being used for it is a must if we want to scale things up with different chains to aggregate data
// also good for future tests as it makes it easier.
contract ConfigScript is Script {
    struct Config {
        uint256 chaindId;
        address linkAddress;
        address usdcTokenAddress;
    }

    mapping(uint256 => Config) public config;

    constructor() {
        config[84532] = Config(
            84532,
            0xE4aB69C077896252FAFBD49EFD26B5D171A32410,
            0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913
        );
    }

    function getConfig(uint256 chaindId) public view returns (Config memory) {
        if (chaindId == 84532) {
            return config[84532];
        }
        revert("Config not found");
    }
}
