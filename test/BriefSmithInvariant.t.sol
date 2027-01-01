// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {BriefSmith} from "../src/BriefSmith.sol";
import {Vm} from "./BriefSmith.t.sol";

contract BriefSmithHandler {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 private constant SUPPLY = 1_000_000_000 * 1e18;

    BriefSmith private immutable token;
    address[3] private actors;
    mapping(address => uint256) private expectedBalance;
    mapping(address => mapping(address => uint256)) private expectedAllowance;
    bool private unexpectedOutcome;

    constructor() {
        token = new BriefSmith();
        actors = [address(this), address(1_001), address(1_002)];
        // Start with a large holder, a dust holder and an empty account.
        require(token.transfer(actors[1], 1));
        expectedBalance[actors[0]] = SUPPLY - 1;
        expectedBalance[actors[1]] = 1;
    }

    function transfer(uint8 senderSeed, uint8 recipientSeed, uint256 seed) external {
        address sender = actors[senderSeed % actors.length];
        address recipient = actors[recipientSeed % actors.length];
        uint256 balance = expectedBalance[sender];
        uint256 amount = _amountNearLimit(seed, balance);
        bool allowed = amount <= balance;
        _callAs(sender, abi.encodeCall(token.transfer, (recipient, amount)), allowed);
        if (allowed) _move(sender, recipient, amount);
    }

    function approve(uint8 ownerSeed, uint8 spenderSeed, uint256 seed) external {
        address owner = actors[ownerSeed % actors.length];
        address spender = actors[spenderSeed % actors.length];
        // Exercise replacement, revocation and standing approvals across pairs.
        uint256 amount = seed % 4 == 0 ? type(uint256).max : _amountNearLimit(seed, SUPPLY);
        _callAs(owner, abi.encodeCall(token.approve, (spender, amount)), true);
        expectedAllowance[owner][spender] = amount;
    }

    function transferFrom(uint8 ownerSeed, uint8 spenderSeed, uint8 recipientSeed, uint256 seed) external {
        address owner = actors[ownerSeed % actors.length];
        address spender = actors[spenderSeed % actors.length];
        address recipient = actors[recipientSeed % actors.length];
        uint256 budget = expectedAllowance[owner][spender];
        uint256 balance = expectedBalance[owner];
        uint256 limit = balance < budget ? balance : budget;
        uint256 amount = _amountNearLimit(seed, limit);
        bool allowed = amount <= limit;
        _callAs(spender, abi.encodeCall(token.transferFrom, (owner, recipient, amount)), allowed);
        if (allowed) {
            _move(owner, recipient, amount);
            if (budget != type(uint256).max) expectedAllowance[owner][spender] -= amount;
        }
    }

    function _move(address from, address to, uint256 amount) private {
        if (from == to) return;
        expectedBalance[from] -= amount;
        expectedBalance[to] += amount;
    }

    function _amountNearLimit(uint256 seed, uint256 limit) private pure returns (uint256) {
        uint256 mode = seed % 7;
        if (mode == 0) return 0;
        if (mode == 1) return 1;
        if (mode == 2) return limit;
        if (mode == 3) return limit + 1;
        return seed % (limit + 1);
    }

    function _callAs(address caller, bytes memory data, bool shouldSucceed) private {
        vm.prank(caller);
        (bool ok, bytes memory result) = address(token).call(data);
        // Preserve mismatches for the invariant even if Foundry ignores handler reverts.
        if (ok != shouldSucceed || (ok && keccak256(result) != keccak256(abi.encode(true)))) {
            unexpectedOutcome = true;
        }
    }

    function checkLedger() external view {
        require(!unexpectedOutcome, "unexpected call result");
        uint256 sum;
        for (uint256 i; i < actors.length; ++i) {
            address owner = actors[i];
            uint256 balance = token.balanceOf(owner);
            require(balance == expectedBalance[owner], "incorrect holder balance");
            sum += balance;
            for (uint256 j; j < actors.length; ++j) {
                address spender = actors[j];
                require(token.allowance(owner, spender) == expectedAllowance[owner][spender], "incorrect allowance");
            }
        }
        require(token.balanceOf(address(0)) == 0, "tokens credited to zero");
        require(sum == SUPPLY && token.totalSupply() == SUPPLY, "supply changed");
    }
}

contract BriefSmithInvariantTest {
    BriefSmithHandler private handler;

    function setUp() public {
        handler = new BriefSmithHandler();
    }

    function targetContracts() public view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(handler);
    }

    /// forge-config: default.invariant.runs = 256
    /// forge-config: default.invariant.depth = 64
    function invariant_balancesAllowancesAndFixedSupplyMatchLedger() public view {
        handler.checkLedger();
    }
}
