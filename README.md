# BriefSmith (BRIEF)

BriefSmith is a fixed-supply ERC-20 for Ethereum mainnet (chain ID 1). One BRIEF equals `10^18` base units. The constructor credits all 1,000,000,000 BRIEF (`10^27` base units) to its immediate caller and emits a single mint `Transfer` event.

## Deployment and operations

Deploy `src/BriefSmith.sol:BriefSmith` with an empty constructor argument list and zero ETH. All metadata and the supply are compile-time constants. The launch factory creates the contract, so it receives the entire initial balance. Before distribution, the factory balance and `totalSupply()` should each equal `1000000000000000000000000000`.

The factory handles distribution. It forwards 10% to the swarm distributor, allocates 80% to seed the BRIEF/IMD pool, and forwards the remaining 10% to `0xff3e8d9ba776662ca6ed1420ee366afb436d2684`. Pool pricing and fees are handled by the launch infrastructure. BRIEF transfers credit the exact amount sent.

After launch, the token requires no initialization or maintenance. The constructor is the only issuance path. There is no administrator or upgrade mechanism. Holders control transfers and spender approvals. Approval replaces the current allowance, zero revokes it, and the maximum `uint256` grants a standing allowance until replaced.

## Local verification

The project uses Foundry and pins Solidity 0.8.26. With this compiler installed, all checks run offline using the files in this repository.

```sh
forge build
FOUNDRY_FUZZ_SEED=0xdc69e7e67dc32476015c90d1272ab1ebc6146da0869c6ccc3f002934a8109d96 forge test
forge fmt --check
```
