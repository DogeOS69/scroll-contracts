// SPDX-License-Identifier: UNLICENSED
pragma solidity =0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {stdToml} from "forge-std/StdToml.sol";

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

import {IMoat} from "../../src/dogeos/IMoat.sol";

import {CONFIG_PATH, CONFIG_CONTRACTS_PATH} from "./Constants.sol";

/// @notice Last step of the L2 ownership handover, run by the deployer after OWNER_ADDR has
///         accepted Moat ownership. The bootstrap keeps the L2 ProxyAdmin with the deployer,
///         because its one-step transfer cannot be undone: this script hands it over only
///         once OWNER_ADDR has proved it can act on L2, then checks every L2 owner.
contract FinalizeL2Ownership is Script {
    using stdToml for string;

    struct Inputs {
        address owner;
        address moat;
        address proxyAdmin;
        // the other L2 contracts transferOwnership() handed to OWNER_ADDR in the bootstrap
        address[] others;
        string[] otherNames;
    }

    function run() external {
        string memory cfg = vm.readFile(CONFIG_PATH);
        uint256 deployerKey = vm.envOr("DEPLOYER_PRIVATE_KEY", uint256(0));
        if (deployerKey == 0) {
            deployerKey = cfg.readUint(".accounts.DEPLOYER_PRIVATE_KEY");
        }
        Inputs memory inputs = _readInputs(cfg, vm.readFile(CONFIG_CONTRACTS_PATH));

        vm.startBroadcast(deployerKey);
        _finalize(inputs);
        vm.stopBroadcast();
    }

    function _readInputs(string memory cfg, string memory contractsCfg) internal pure returns (Inputs memory inputs) {
        inputs.owner = _nonzero(cfg.readAddress(".accounts.OWNER_ADDR"), "OWNER_ADDR");
        inputs.moat = _nonzero(contractsCfg.readAddress(".L2_MOAT_PROXY_ADDR"), "L2_MOAT_PROXY_ADDR");
        inputs.proxyAdmin = _nonzero(contractsCfg.readAddress(".L2_PROXY_ADMIN_ADDR"), "L2_PROXY_ADMIN_ADDR");
        string[6] memory keys = [
            "L1_GAS_PRICE_ORACLE_ADDR",
            "L2_MESSAGE_QUEUE_ADDR",
            "L2_DOGEOS_MESSENGER_PROXY_ADDR",
            "L2_TX_FEE_VAULT_ADDR",
            "L2_WHITELIST_ADDR",
            "L2_SYSTEM_CONFIG_PROXY_ADDR"
        ];
        inputs.others = new address[](keys.length);
        inputs.otherNames = new string[](keys.length);
        for (uint256 i = 0; i < keys.length; i++) {
            inputs.others[i] = _nonzero(contractsCfg.readAddress(string.concat(".", keys[i])), keys[i]);
            inputs.otherNames[i] = keys[i];
        }
    }

    function _finalize(Inputs memory inputs) internal {
        IMoat moat = IMoat(inputs.moat);
        require(
            moat.owner() == inputs.owner && moat.pendingOwner() == address(0),
            "Moat handover not accepted: OWNER_ADDR must call acceptOwnership() on the Moat first; nothing changed"
        );
        _requireOthersOwned(inputs);

        if (Ownable(inputs.proxyAdmin).owner() != inputs.owner) {
            console.log("Transferring the L2 ProxyAdmin to OWNER_ADDR:", inputs.owner);
            Ownable(inputs.proxyAdmin).transferOwnership(inputs.owner);
        } else {
            console.log("L2 ProxyAdmin already owned by OWNER_ADDR - skipping");
        }

        require(Ownable(inputs.proxyAdmin).owner() == inputs.owner, "L2 ProxyAdmin is not owned by OWNER_ADDR");
        require(moat.owner() == inputs.owner && moat.pendingOwner() == address(0), "Moat ownership changed");
        _requireOthersOwned(inputs);
        console.log("L2 ownership handover complete: every L2 contract is owned by OWNER_ADDR.");
    }

    function _requireOthersOwned(Inputs memory inputs) private view {
        for (uint256 i = 0; i < inputs.others.length; i++) {
            require(
                Ownable(inputs.others[i]).owner() == inputs.owner,
                string.concat(inputs.otherNames[i], " is not owned by OWNER_ADDR")
            );
        }
    }

    function _nonzero(address addr, string memory name) private pure returns (address) {
        require(addr != address(0), string.concat(name, " is zero"));
        return addr;
    }
}
