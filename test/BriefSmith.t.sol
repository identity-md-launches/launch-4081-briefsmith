// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {BriefSmith} from "../src/BriefSmith.sol";

interface Vm {
    function prank(address caller) external;
    function expectRevert(bytes calldata reason) external;
    function expectEmit(bool topic1, bool topic2, bool topic3, bool data) external;
}

contract BriefSmithTest {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 private constant SUPPLY = 10 ** 27;
    address private constant HOLDER = address(1_001);
    address private constant SPENDER = address(1_002);
    address private constant RECIPIENT = address(1_003);

    BriefSmith private token;

    function setUp() public {
        token = new BriefSmith();
    }

    function testConstructorIssuesEntireSupplyToCreatingContract() public {
        vm.expectEmit(true, true, false, true);
        emit BriefSmith.Transfer(address(0), address(this), SUPPLY);
        BriefSmith fresh = new BriefSmith();
        assert(keccak256(bytes(fresh.name())) == keccak256("BriefSmith"));
        assert(keccak256(bytes(fresh.symbol())) == keccak256("BRIEF"));
        assert(fresh.decimals() == 18);
        assert(fresh.totalSupply() == SUPPLY);
        assert(fresh.balanceOf(address(this)) == SUPPLY);
    }

    function testFuzzTransfersConserveSupply(uint256 input, uint256 delegatedInput) public {
        uint256 amount = input % (SUPPLY + 1);
        uint256 delegated = delegatedInput % (amount + 1);
        vm.expectEmit(true, true, false, true);
        emit BriefSmith.Transfer(address(this), HOLDER, amount);
        assert(token.transfer(HOLDER, amount));

        vm.expectEmit(true, true, false, true);
        emit BriefSmith.Approval(HOLDER, SPENDER, amount);
        vm.prank(HOLDER);
        assert(token.approve(SPENDER, amount));

        vm.expectEmit(true, true, false, true);
        emit BriefSmith.Transfer(HOLDER, RECIPIENT, delegated);
        vm.prank(SPENDER);
        assert(token.transferFrom(HOLDER, RECIPIENT, delegated));
        assert(token.balanceOf(address(this)) == SUPPLY - amount);
        assert(token.balanceOf(HOLDER) == amount - delegated);
        assert(token.balanceOf(RECIPIENT) == delegated);
        assert(token.allowance(HOLDER, SPENDER) == amount - delegated);
        assert(token.totalSupply() == SUPPLY);
    }

    function testSelfAndZeroTransfers() public {
        assert(token.transfer(address(this), SUPPLY));
        assert(token.balanceOf(address(this)) == SUPPLY);
        vm.expectEmit(true, true, false, true);
        emit BriefSmith.Transfer(HOLDER, RECIPIENT, 0);
        vm.prank(HOLDER);
        assert(token.transfer(RECIPIENT, 0));
        assert(token.balanceOf(RECIPIENT) == 0);
    }

    function testInfiniteApprovalCanBeReplacedAndRevoked() public {
        assert(token.approve(SPENDER, type(uint256).max));
        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), RECIPIENT, 50));
        assert(token.allowance(address(this), SPENDER) == type(uint256).max);
        assert(token.approve(SPENDER, 30));
        assert(token.allowance(address(this), SPENDER) == 30);
        assert(token.approve(SPENDER, 0));
        vm.expectRevert(abi.encodeWithSelector(BriefSmith.ERC20InsufficientAllowance.selector, SPENDER, 0, 1));
        vm.prank(SPENDER);
        token.transferFrom(address(this), RECIPIENT, 1);
        assert(token.balanceOf(RECIPIENT) == 50);
    }

    function testDeployerCannotSpendHoldersBalanceWithoutApproval() public {
        assert(token.transfer(HOLDER, 100));
        vm.prank(HOLDER);
        assert(token.approve(SPENDER, 100));
        vm.expectRevert(abi.encodeWithSelector(BriefSmith.ERC20InsufficientAllowance.selector, address(this), 0, 1));
        token.transferFrom(HOLDER, RECIPIENT, 1);
        vm.expectRevert(abi.encodeWithSelector(BriefSmith.ERC20InsufficientAllowance.selector, SPENDER, 100, 101));
        vm.prank(SPENDER);
        token.transferFrom(HOLDER, RECIPIENT, 101);
        assert(token.allowance(HOLDER, SPENDER) == 100);
        assert(token.balanceOf(HOLDER) == 100);
        assert(token.balanceOf(RECIPIENT) == 0);
    }

    function testInsufficientBalancePreservesAllowance() public {
        assert(token.transfer(HOLDER, 10));
        vm.prank(HOLDER);
        assert(token.approve(SPENDER, 11));
        vm.expectRevert(abi.encodeWithSelector(BriefSmith.ERC20InsufficientBalance.selector, HOLDER, 10, 11));
        vm.prank(SPENDER);
        token.transferFrom(HOLDER, RECIPIENT, 11);
        assert(token.allowance(HOLDER, SPENDER) == 11);
        assert(token.balanceOf(HOLDER) == 10);
        assert(token.balanceOf(RECIPIENT) == 0);
    }

    function testRejectsZeroAddresses() public {
        vm.expectRevert(abi.encodeWithSelector(BriefSmith.ERC20InvalidReceiver.selector, address(0)));
        token.transfer(address(0), 1);
        vm.expectRevert(abi.encodeWithSelector(BriefSmith.ERC20InvalidSpender.selector, address(0)));
        token.approve(address(0), 1);
        vm.expectRevert(abi.encodeWithSelector(BriefSmith.ERC20InvalidSender.selector, address(0)));
        token.transferFrom(address(0), HOLDER, 0);
        assert(token.balanceOf(address(this)) == SUPPLY);
    }

    function testFullSupplyRoundTripDoesNotRestoreSpentApproval() public {
        assert(token.approve(SPENDER, SUPPLY));
        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), HOLDER, SUPPLY));
        assert(token.balanceOf(address(this)) == 0);
        assert(token.balanceOf(HOLDER) == SUPPLY);
        vm.prank(HOLDER);
        assert(token.transfer(address(this), SUPPLY));

        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(HOLDER) == 0);
        assert(token.allowance(address(this), SPENDER) == 0);
        vm.expectRevert(abi.encodeWithSelector(BriefSmith.ERC20InsufficientAllowance.selector, SPENDER, 0, 1));
        vm.prank(SPENDER);
        token.transferFrom(address(this), HOLDER, 1);
    }

    function testDelegatedSelfTransferConsumesFiniteApprovalNearMax() public {
        uint256 approval = type(uint256).max - 1;
        assert(token.approve(SPENDER, approval));
        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), address(this), 1));
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(SPENDER) == 0);
        assert(token.allowance(address(this), SPENDER) == approval - 1);
    }

    function testRejectedRecipientLeavesApprovalUsable() public {
        assert(token.approve(SPENDER, 1));
        vm.expectRevert(abi.encodeWithSelector(BriefSmith.ERC20InvalidReceiver.selector, address(0)));
        vm.prank(SPENDER);
        token.transferFrom(address(this), address(0), 1);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(address(0)) == 0);
        assert(token.allowance(address(this), SPENDER) == 1);

        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), RECIPIENT, 1));
        assert(token.balanceOf(RECIPIENT) == 1);
        assert(token.allowance(address(this), SPENDER) == 0);
    }

    function testZeroDelegatedTransferFromUnfundedHolderEmitsTransfer() public {
        vm.expectEmit(true, true, false, true);
        emit BriefSmith.Transfer(HOLDER, RECIPIENT, 0);
        vm.prank(SPENDER);
        assert(token.transferFrom(HOLDER, RECIPIENT, 0));
        assert(token.balanceOf(HOLDER) == 0);
        assert(token.balanceOf(RECIPIENT) == 0);
        assert(token.allowance(HOLDER, SPENDER) == 0);
    }

    /// forge-config: default.fuzz.runs = 1000
    function testFuzzHolderCannotTransferBeyondBalance(uint256 balanceSeed, bool toSelf, bool useMax) public {
        uint256 balance = balanceSeed % (SUPPLY + 1);
        assert(token.transfer(HOLDER, balance));
        uint256 wanted = useMax ? type(uint256).max : balance + 1;
        vm.expectRevert(abi.encodeWithSelector(BriefSmith.ERC20InsufficientBalance.selector, HOLDER, balance, wanted));
        vm.prank(HOLDER);
        token.transfer(toSelf ? HOLDER : RECIPIENT, wanted);
        assert(token.balanceOf(HOLDER) == balance);
        assert(token.balanceOf(RECIPIENT) == 0);
        assert(token.balanceOf(address(this)) == SUPPLY - balance);
    }
}
