// SPDX-License-Identifier: MIT

pragma solidity =0.8.24;

import {ProxyAdmin} from "@openzeppelin/contracts/proxy/transparent/ProxyAdmin.sol";

import {FinalizeL2Ownership} from "../../../scripts/deterministic/FinalizeL2Ownership.s.sol";
import {Moat} from "../../dogeos/Moat.sol";
import {MoatTestBase} from "./MoatTestBase.t.sol";

contract FinalizeL2OwnershipHarness is FinalizeL2Ownership {
    function finalize(Inputs memory inputs) external {
        _finalize(inputs);
    }
}

contract FinalizeL2OwnershipTest is MoatTestBase {
    address private constant OWNER = address(0x5AFE);

    FinalizeL2OwnershipHarness private _script;
    ProxyAdmin private _proxyAdmin;
    ProxyAdmin private _other;
    Moat private _moat;

    function setUp() external {
        _script = new FinalizeL2OwnershipHarness();

        // The deployer (the harness, as forge scripts broadcast from it) holds everything,
        // as after the bootstrap: the ProxyAdmin, the Moat with OWNER nominated, and the
        // other contracts already handed to OWNER in one step.
        (ProxyAdmin admin, address proxy) = _deployEmptyProxy();
        _moat = _installMoat(
            admin,
            proxy,
            makeAddr("messenger"),
            MoatConfig(address(_script), address(0), 0, 0, 1 ether, address(0))
        );
        vm.prank(address(_script));
        _moat.transferOwnership(OWNER);

        _proxyAdmin = new ProxyAdmin();
        _proxyAdmin.transferOwnership(address(_script));
        _other = new ProxyAdmin();
        _other.transferOwnership(OWNER);
    }

    function _inputs() private view returns (FinalizeL2Ownership.Inputs memory inputs) {
        inputs.owner = OWNER;
        inputs.moat = address(_moat);
        inputs.proxyAdmin = address(_proxyAdmin);
        inputs.others = new address[](1);
        inputs.others[0] = address(_other);
        inputs.otherNames = new string[](1);
        inputs.otherNames[0] = "OTHER";
    }

    function testRefusesBeforeMoatAccept() external {
        vm.expectRevert(
            "Moat handover not accepted: OWNER_ADDR must call acceptOwnership() on the Moat first; nothing changed"
        );
        _script.finalize(_inputs());
        assertEq(_proxyAdmin.owner(), address(_script));
    }

    function testRefusesWhenAnotherContractIsNotHandedOver() external {
        vm.prank(OWNER);
        _moat.acceptOwnership();
        vm.prank(OWNER);
        _other.transferOwnership(address(0xBAD));

        vm.expectRevert("OTHER is not owned by OWNER_ADDR");
        _script.finalize(_inputs());
        assertEq(_proxyAdmin.owner(), address(_script));
    }

    function testTransfersProxyAdminAfterMoatAccept() external {
        vm.prank(OWNER);
        _moat.acceptOwnership();

        _script.finalize(_inputs());

        assertEq(_proxyAdmin.owner(), OWNER);
        assertEq(_moat.owner(), OWNER);
        assertEq(_moat.pendingOwner(), address(0));

        // rerunning once complete is a no-op
        _script.finalize(_inputs());
        assertEq(_proxyAdmin.owner(), OWNER);
    }
}
