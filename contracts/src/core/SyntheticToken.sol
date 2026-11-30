// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";

/**
 * @title SyntheticToken
 * @notice ERC-20 token representing a synthetic stock position
 * @dev Mint/burn controlled by authorized minters (CollateralVault)
 */
contract SyntheticToken is
    ERC20,
    ERC20Burnable,
    ERC20Permit,
    AccessControl,
    Pausable
{
    // ============ Constants ============
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");

    // ============ State Variables ============

    /// @notice The stock symbol this token represents (e.g., "AAPL")
    bytes32 public immutable stockSymbol;

    /// @notice The stock registry address
    address public immutable stockRegistry;

    /// @notice Exchange code (0=NYSE, 1=NASDAQ, 2=B3)
    uint8 public immutable exchange;

    /// @notice Total minted supply (excludes burned tokens)
    uint256 public totalMinted;

    /// @notice Total burned supply
    uint256 public totalBurned;

    // ============ Events ============

    event Minted(address indexed to, uint256 amount, address indexed minter);
    event Burned(address indexed from, uint256 amount, address indexed burner);
    event MinterAdded(address indexed minter);
    event MinterRemoved(address indexed minter);

    // ============ Errors ============

    error InvalidAddress();
    error InvalidSymbol();
    error NotMinter();
    error ZeroAmount();

    // ============ Constructor ============

    /**
     * @notice Create a new synthetic stock token
     * @param _name Token name (e.g., "Synthetic Apple Inc.")
     * @param _symbol Token symbol (e.g., "sAAPL")
     * @param _stockSymbol Underlying stock symbol (e.g., "AAPL")
     * @param _stockRegistry Stock registry contract address
     * @param _exchange Exchange code
     * @param _admin Admin address
     */
    constructor(
        string memory _name,
        string memory _symbol,
        bytes32 _stockSymbol,
        address _stockRegistry,
        uint8 _exchange,
        address _admin
    ) ERC20(_name, _symbol) ERC20Permit(_name) {
        if (_stockSymbol == bytes32(0)) revert InvalidSymbol();
        if (_stockRegistry == address(0)) revert InvalidAddress();
        if (_admin == address(0)) revert InvalidAddress();

        stockSymbol = _stockSymbol;
        stockRegistry = _stockRegistry;
        exchange = _exchange;

        _grantRole(DEFAULT_ADMIN_ROLE, _admin);
        _grantRole(PAUSER_ROLE, _admin);
    }

    // ============ External Functions ============

    /**
     * @notice Mint new synthetic tokens
     * @dev Only callable by authorized minters (CollateralVault)
     * @param to Recipient address
     * @param amount Amount to mint
     */
    function mint(
        address to,
        uint256 amount
    ) external onlyRole(MINTER_ROLE) whenNotPaused {
        if (to == address(0)) revert InvalidAddress();
        if (amount == 0) revert ZeroAmount();

        totalMinted += amount;
        _mint(to, amount);

        emit Minted(to, amount, msg.sender);
    }

    /**
     * @notice Burn synthetic tokens
     * @dev Only callable by authorized minters (CollateralVault)
     * @param from Address to burn from
     * @param amount Amount to burn
     */
    function burn(
        address from,
        uint256 amount
    ) external onlyRole(MINTER_ROLE) whenNotPaused {
        if (from == address(0)) revert InvalidAddress();
        if (amount == 0) revert ZeroAmount();

        totalBurned += amount;
        _burn(from, amount);

        emit Burned(from, amount, msg.sender);
    }

    /**
     * @notice Add a minter role
     * @param minter Address to grant minter role
     */
    function addMinter(address minter) external onlyRole(DEFAULT_ADMIN_ROLE) {
        if (minter == address(0)) revert InvalidAddress();
        _grantRole(MINTER_ROLE, minter);
        emit MinterAdded(minter);
    }

    /**
     * @notice Remove a minter role
     * @param minter Address to revoke minter role from
     */
    function removeMinter(
        address minter
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        _revokeRole(MINTER_ROLE, minter);
        emit MinterRemoved(minter);
    }

    /**
     * @notice Pause token transfers
     */
    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    /**
     * @notice Unpause token transfers
     */
    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    // ============ View Functions ============

    /**
     * @notice Get net supply (minted - burned)
     */
    function netSupply() external view returns (uint256) {
        return totalMinted - totalBurned;
    }

    /**
     * @notice Check if address is a minter
     */
    function isMinter(address account) external view returns (bool) {
        return hasRole(MINTER_ROLE, account);
    }

    /**
     * @notice Decimals override (stocks typically use 8 decimals)
     */
    function decimals() public pure override returns (uint8) {
        return 8;
    }

    // ============ Internal Functions ============

    /**
     * @notice Override _update to add whenNotPaused modifier
     */
    function _update(
        address from,
        address to,
        uint256 amount
    ) internal override whenNotPaused {
        super._update(from, to, amount);
    }
}

/**
 * @title SyntheticTokenFactory
 * @notice Factory for deploying synthetic stock tokens
 */
contract SyntheticTokenFactory is AccessControl {
    bytes32 public constant DEPLOYER_ROLE = keccak256("DEPLOYER_ROLE");

    /// @notice Stock registry address
    address public immutable stockRegistry;

    /// @notice Mapping from stock symbol to synthetic token
    mapping(bytes32 => address) public syntheticTokens;

    /// @notice Array of all deployed tokens
    address[] public deployedTokens;

    // ============ Events ============

    event SyntheticTokenDeployed(
        bytes32 indexed stockSymbol,
        address indexed tokenAddress,
        string name,
        string symbol
    );

    // ============ Errors ============

    error TokenAlreadyExists(bytes32 symbol);
    error InvalidAddress();
    error InvalidSymbol();

    // ============ Constructor ============

    constructor(address _stockRegistry, address admin) {
        if (_stockRegistry == address(0)) revert InvalidAddress();
        if (admin == address(0)) revert InvalidAddress();

        stockRegistry = _stockRegistry;

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(DEPLOYER_ROLE, admin);
    }

    // ============ External Functions ============

    /**
     * @notice Deploy a new synthetic token for a stock
     * @param stockSymbol Stock ticker symbol
     * @param companyName Full company name
     * @param exchange Exchange code
     * @param collateralVault CollateralVault address to grant minter role
     */
    function deploySyntheticToken(
        bytes32 stockSymbol,
        string calldata companyName,
        uint8 exchange,
        address collateralVault
    ) external onlyRole(DEPLOYER_ROLE) returns (address) {
        if (stockSymbol == bytes32(0)) revert InvalidSymbol();
        if (syntheticTokens[stockSymbol] != address(0))
            revert TokenAlreadyExists(stockSymbol);
        if (collateralVault == address(0)) revert InvalidAddress();

        // Convert bytes32 to string for symbol
        string memory symbolStr = _bytes32ToString(stockSymbol);
        string memory tokenName = string(
            abi.encodePacked("Synthetic ", companyName)
        );
        string memory tokenSymbol = string(abi.encodePacked("s", symbolStr));

        SyntheticToken token = new SyntheticToken(
            tokenName,
            tokenSymbol,
            stockSymbol,
            stockRegistry,
            exchange,
            address(this)
        );

        // Grant minter role to collateral vault
        token.addMinter(collateralVault);

        // Transfer admin to this contract's admin
        token.grantRole(token.DEFAULT_ADMIN_ROLE(), msg.sender);

        address tokenAddress = address(token);
        syntheticTokens[stockSymbol] = tokenAddress;
        deployedTokens.push(tokenAddress);

        emit SyntheticTokenDeployed(
            stockSymbol,
            tokenAddress,
            tokenName,
            tokenSymbol
        );

        return tokenAddress;
    }

    /**
     * @notice Batch deploy synthetic tokens
     */
    function deploySyntheticTokenBatch(
        bytes32[] calldata stockSymbols,
        string[] calldata companyNames,
        uint8[] calldata exchanges,
        address collateralVault
    ) external onlyRole(DEPLOYER_ROLE) returns (address[] memory) {
        require(
            stockSymbols.length == companyNames.length &&
                stockSymbols.length == exchanges.length,
            "Length mismatch"
        );

        address[] memory tokens = new address[](stockSymbols.length);

        for (uint256 i = 0; i < stockSymbols.length; i++) {
            if (syntheticTokens[stockSymbols[i]] != address(0)) continue;

            string memory symbolStr = _bytes32ToString(stockSymbols[i]);
            string memory tokenName = string(
                abi.encodePacked("Synthetic ", companyNames[i])
            );
            string memory tokenSymbol = string(
                abi.encodePacked("s", symbolStr)
            );

            SyntheticToken token = new SyntheticToken(
                tokenName,
                tokenSymbol,
                stockSymbols[i],
                stockRegistry,
                exchanges[i],
                address(this)
            );

            token.addMinter(collateralVault);
            token.grantRole(token.DEFAULT_ADMIN_ROLE(), msg.sender);

            address tokenAddress = address(token);
            syntheticTokens[stockSymbols[i]] = tokenAddress;
            deployedTokens.push(tokenAddress);
            tokens[i] = tokenAddress;

            emit SyntheticTokenDeployed(
                stockSymbols[i],
                tokenAddress,
                tokenName,
                tokenSymbol
            );
        }

        return tokens;
    }

    // ============ View Functions ============

    /**
     * @notice Get synthetic token for a stock
     */
    function getSyntheticToken(
        bytes32 stockSymbol
    ) external view returns (address) {
        return syntheticTokens[stockSymbol];
    }

    /**
     * @notice Get all deployed tokens
     */
    function getAllDeployedTokens() external view returns (address[] memory) {
        return deployedTokens;
    }

    /**
     * @notice Get number of deployed tokens
     */
    function deployedTokenCount() external view returns (uint256) {
        return deployedTokens.length;
    }

    // ============ Internal Functions ============

    /**
     * @notice Convert bytes32 to string (removes trailing zeros)
     */
    function _bytes32ToString(
        bytes32 value
    ) internal pure returns (string memory) {
        bytes memory result = new bytes(32);
        uint256 len = 0;

        for (uint256 i = 0; i < 32; i++) {
            if (value[i] != 0) {
                result[len] = value[i];
                len++;
            }
        }

        bytes memory trimmed = new bytes(len);
        for (uint256 i = 0; i < len; i++) {
            trimmed[i] = result[i];
        }

        return string(trimmed);
    }
}
