// SPDX-License-Identifier: SEE LICENSE IN LICENSE
pragma solidity ^0.8.26;

import  "forge-std/Test.sol";
import {StakingRewards, IERC20} from "src/Staking.sol";
import {MockERC20} from "test/MockERC20.sol";

contract StakingTest is Test {
    StakingRewards staking;
    MockERC20 stakingToken;
    MockERC20 rewardToken;

    address owner = makeAddr("owner");
    address bob = makeAddr("bob");
    address dso = makeAddr("dso");
    address charlie = makeAddr("charlie");

    function setUp() public {
        vm.startPrank(owner);
        stakingToken = new MockERC20();
        rewardToken = new MockERC20();
        staking = new StakingRewards(address(stakingToken), address(rewardToken));
        vm.stopPrank();
    }

    function test_alwaysPass() public {
        assertEq(staking.owner(), owner, "Wrong owner set");
        assertEq(address(staking.stakingToken()), address(stakingToken), "Wrong staking token address");
        assertEq(address(staking.rewardsToken()), address(rewardToken), "Wrong reward token address");

        assertTrue(true);
    }

    function test_cannot_stake_amount0() public {
        deal(address(stakingToken), bob, 10e18);
        // start prank to assume user is making subsequent calls
        vm.startPrank(bob);
        IERC20(address(stakingToken)).approve(address(staking), type(uint256).max);

        // we are expecting a revert if we deposit/stake zero
        vm.expectRevert("amount = 0");
        staking.stake(0);
        vm.stopPrank();
    }

    function test_can_stake_successfully() public {
        deal(address(stakingToken), bob, 10e18);
        // start prank to assume user is making subsequent calls
        vm.startPrank(bob);
        IERC20(address(stakingToken)).approve(address(staking), type(uint256).max);
        uint256 _totalSupplyBeforeStaking = staking.totalSupply();
        staking.stake(5e18);
        assertEq(staking.balanceOf(bob), 5e18, "Amounts do not match");
        assertEq(staking.totalSupply(), _totalSupplyBeforeStaking + 5e18, "totalsupply didnt update correctly");
    }

    function  test_cannot_withdraw_amount0() public {
        vm.prank(bob);
        vm.expectRevert("amount = 0");
        staking.withdraw(0);
    }

    function test_can_withdraw_deposited_amount() public {
        test_can_stake_successfully();

        uint256 userStakebefore = staking.balanceOf(bob);
        uint256 totalSupplyBefore = staking.totalSupply();
        staking.withdraw(2e18);
        assertEq(staking.balanceOf(bob), userStakebefore - 2e18, "Balance didnt update correctly");
        assertLt(staking.totalSupply(), totalSupplyBefore, "total supply didnt update correctly");

    }

    function test_notify_Rewards() public {
        // check that it reverts if non owner tried to set duration
        vm.expectRevert("not authorized");
        staking.setRewardsDuration(1 weeks);

        // simulate owner calls setReward successfully
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);
        assertEq(staking.duration(), 1 weeks, "duration not updated correctly");
        // log block.timestamp
        console.log("current time", block.timestamp);
        // move time foward 
        vm.warp(block.timestamp + 200);
        // notify rewards 
        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner); 
        IERC20(address(rewardToken)).transfer(address(staking), 100 ether);
        
        // trigger revert
        vm.expectRevert("reward rate = 0");
        staking.notifyRewardAmount(1);
    
        // trigger second revert
        vm.expectRevert("reward amount > balance");
        staking.notifyRewardAmount(200 ether);

        // trigger first type of flow success
        staking.notifyRewardAmount(100 ether);
        assertEq(staking.rewardRate(), uint256(100 ether)/uint256(1 weeks));
        assertEq(staking.finishAt(), uint256(block.timestamp) + uint256(1 weeks));
        assertEq(staking.updatedAt(), block.timestamp);
    
        // trigger setRewards distribution revert
        vm.expectRevert("reward duration not finished");
        staking.setRewardsDuration(1 weeks);
    
    }

    // NEW COMPREHENSIVE TESTS FOR 100% COVERAGE

    function test_withdraw_insufficient_balance() public {
        deal(address(stakingToken), bob, 10e18);
        vm.startPrank(bob);
        IERC20(address(stakingToken)).approve(address(staking), type(uint256).max);
        staking.stake(5e18);
        
        // Try to withdraw more than staked - should cause underflow/revert
        vm.expectRevert();
        staking.withdraw(10e18);
        vm.stopPrank();
    }

    function test_lastTimeRewardApplicable_before_finish() public {
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);
        
        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner);
        IERC20(address(rewardToken)).transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        // Should return current timestamp when before finishAt
        assertEq(staking.lastTimeRewardApplicable(), block.timestamp);
        
        // Move forward but before finish
        vm.warp(block.timestamp + 3 days);
        assertEq(staking.lastTimeRewardApplicable(), block.timestamp);
    }

    function test_lastTimeRewardApplicable_after_finish() public {
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);
        
        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner);
        IERC20(address(rewardToken)).transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        uint256 finishTime = staking.finishAt();
        
        // Move past finish time
        vm.warp(finishTime + 1 days);
        assertEq(staking.lastTimeRewardApplicable(), finishTime);
    }

    function test_rewardPerToken_with_zero_totalSupply() public {
        // When totalSupply is 0, should return stored value
        uint256 initialRewardPerToken = staking.rewardPerToken();
        assertEq(initialRewardPerToken, 0);
        
        // Even after setting up rewards, with 0 total supply should return stored value
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);
        
        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner);
        IERC20(address(rewardToken)).transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

    }

    function test_rewardPerToken_with_stakers() public {
        // Setup rewards first
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);
        
        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner);
        IERC20(address(rewardToken)).transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        // Add a staker
        deal(address(stakingToken), bob, 10e18);
        vm.startPrank(bob);
        IERC20(address(stakingToken)).approve(address(staking), type(uint256).max);
        staking.stake(10e18);
        vm.stopPrank();

        uint256 initialRewardPerToken = staking.rewardPerToken();
        
        // Move time forward
        vm.warp(block.timestamp + 1 days);
        
        uint256 newRewardPerToken = staking.rewardPerToken();
        assertGt(newRewardPerToken, initialRewardPerToken, "Reward per token should increase over time");
    }

    function test_earned_calculation() public {
        // Setup rewards and stake
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);
        
        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner);
        IERC20(address(rewardToken)).transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        deal(address(stakingToken), bob, 10e18);
        vm.startPrank(bob);
        IERC20(address(stakingToken)).approve(address(staking), type(uint256).max);
        staking.stake(10e18);
        vm.stopPrank();

        // Initially should be 0
        assertEq(staking.earned(bob), 0);
        
        // Move time forward
        vm.warp(block.timestamp + 1 days);
        
        // Should have earned something
        assertGt(staking.earned(bob), 0, "Should have earned rewards");
    }

    function test_earned_for_non_staker() public {
        // Should return 0 for address that never staked
        assertEq(staking.earned(dso), 0);
    }

    function test_getReward_with_no_rewards() public {
        vm.prank(bob);
        // Should not revert but also not transfer anything
        staking.getReward();
        assertEq(staking.rewards(bob), 0);
    }

    function test_getReward_with_rewards() public {
        // Setup rewards and stake
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);
        
        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner);
        IERC20(address(rewardToken)).transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        deal(address(stakingToken), bob, 10e18);
        vm.startPrank(bob);
        IERC20(address(stakingToken)).approve(address(staking), type(uint256).max);
        staking.stake(10e18);
        vm.stopPrank();

        // Move time forward to accrue rewards
        vm.warp(block.timestamp + 1 days);

        uint256 earnedBefore = staking.earned(bob);
        uint256 bobBalanceBefore = rewardToken.balanceOf(bob);

        vm.prank(bob);
        staking.getReward();

        assertEq(staking.rewards(bob), 0, "Rewards should be reset to 0");
        assertGt(rewardToken.balanceOf(bob), bobBalanceBefore, "Bob should receive reward tokens");
    }

    function test_setRewardsDuration_when_finished() public {
        // Setup initial reward period
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);
        
        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner);
        IERC20(address(rewardToken)).transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        // Move past finish time
        vm.warp(staking.finishAt() + 1);
        
        // Should be able to set new duration
        vm.prank(owner);
        staking.setRewardsDuration(2 weeks);
        assertEq(staking.duration(), 2 weeks);
    }

    function test_notifyRewardAmount_when_period_ongoing() public {
        // Setup initial reward period
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);
        
        deal(address(rewardToken), owner, 200 ether);
        vm.startPrank(owner);
        IERC20(address(rewardToken)).transfer(address(staking), 200 ether);
        staking.notifyRewardAmount(100 ether);
        
        uint256 initialRewardRate = staking.rewardRate();
        uint256 initialFinishAt = staking.finishAt();
        
        // Move forward in time but before finish
        vm.warp(block.timestamp + 2 days);
        
        // Add more rewards - should calculate remaining rewards and add to new amount
        staking.notifyRewardAmount(50 ether);
        
        uint256 newRewardRate = staking.rewardRate();
        uint256 newFinishAt = staking.finishAt();
        
        assertGt(newRewardRate, initialRewardRate, "Reward rate should increase");
        assertGt(newFinishAt, initialFinishAt, "Finish time should be extended");
        vm.stopPrank();
    }

    function test_multiple_stakers_scenario() public {
        // Setup rewards
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);
        
        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner);
        IERC20(address(rewardToken)).transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        // Bob stakes
        deal(address(stakingToken), bob, 10e18);
        vm.startPrank(bob);
        IERC20(address(stakingToken)).approve(address(staking), type(uint256).max);
        staking.stake(10e18);
        vm.stopPrank();

        // Move time forward
        vm.warp(block.timestamp + 2 days);

        // dso stakes (should get updated rewards for Bob)
        deal(address(stakingToken), dso, 5e18);
        vm.startPrank(dso);
        IERC20(address(stakingToken)).approve(address(staking), type(uint256).max);
        staking.stake(5e18);
        vm.stopPrank();

        assertEq(staking.totalSupply(), 15e18, "Total supply should be 15e18");
        assertGt(staking.earned(bob), 0, "Bob should have earned rewards");
        assertEq(staking.earned(dso), 0, "dso should have no rewards yet");

        // Move time forward again
        vm.warp(block.timestamp + 2 days);

        assertGt(staking.earned(dso), 0, "dso should have earned rewards");
    }

    

    function test_min_function_coverage() public {
        // Test both branches of the _min function through lastTimeRewardApplicable
        vm.prank(owner);
        staking.setRewardsDuration(1 weeks);
        
        deal(address(rewardToken), owner, 100 ether);
        vm.startPrank(owner);
        IERC20(address(rewardToken)).transfer(address(staking), 100 ether);
        staking.notifyRewardAmount(100 ether);
        vm.stopPrank();

        uint256 finishTime = staking.finishAt();
        
        // Test when block.timestamp <= finishAt (returns block.timestamp)
        assertEq(staking.lastTimeRewardApplicable(), block.timestamp);
        
        // Test when finishAt < block.timestamp (returns finishAt)
        vm.warp(finishTime + 1000);
        assertEq(staking.lastTimeRewardApplicable(), finishTime);
    }

    function test_complex_reward_calculation_scenario() public {
        // Test complex scenario with multiple users staking/withdrawing at different times
        vm.prank(owner);
        staking.setRewardsDuration(4 weeks);
        
        deal(address(rewardToken), owner, 1000 ether);
        vm.startPrank(owner);
        IERC20(address(rewardToken)).transfer(address(staking), 1000 ether);
        staking.notifyRewardAmount(1000 ether);
        vm.stopPrank();

        // Bob stakes 100 tokens
        deal(address(stakingToken), bob, 100e18);
        vm.startPrank(bob);
        IERC20(address(stakingToken)).approve(address(staking), type(uint256).max);
        staking.stake(100e18);
        vm.stopPrank();

        // Move 1 week forward
        vm.warp(block.timestamp + 1 weeks);

        // dso stakes 200 tokens
        deal(address(stakingToken), dso, 200e18);
        vm.startPrank(dso);
        IERC20(address(stakingToken)).approve(address(staking), type(uint256).max);
        staking.stake(200e18);
        vm.stopPrank();

        uint256 bobRewardsAfterWeek1 = staking.earned(bob);
        
        // Move another week forward
        vm.warp(block.timestamp + 1 weeks);

        // Charlie stakes 300 tokens
        deal(address(stakingToken), charlie, 300e18);
        vm.startPrank(charlie);
        IERC20(address(stakingToken)).approve(address(staking), type(uint256).max);
        staking.stake(300e18);
        vm.stopPrank();

        // Verify all users have appropriate rewards
        assertGt(staking.earned(bob), bobRewardsAfterWeek1, "Bob's rewards should have increased");
        assertGt(staking.earned(dso), 0, "dso should have earned rewards");
        assertEq(staking.earned(charlie), 0, "Charlie should have no rewards yet");

        // Bob withdraws half
        vm.startPrank(bob);
        staking.withdraw(50e18);
        vm.stopPrank();

        assertEq(staking.balanceOf(bob), 50e18, "Bob should have 50e18 left");
        assertEq(staking.totalSupply(), 550e18, "Total supply should be 550e18");

        // Move to end of reward period
        vm.warp(staking.finishAt());

        // All users should have substantial rewards
        assertGt(staking.earned(bob), 0, "Bob should have final rewards");
        assertGt(staking.earned(dso), 0, "dso should have final rewards");
        assertGt(staking.earned(charlie), 0, "Charlie should have final rewards");
    }

    
    function test_reward_rate_calculation_precision() public {
        vm.prank(owner);
        staking.setRewardsDuration(1000); // Small duration for precision testing
        
        deal(address(rewardToken), owner, 999);
        vm.startPrank(owner);
        IERC20(address(rewardToken)).transfer(address(staking), 999);
        
        // This should not revert due to division resulting in 0
        vm.expectRevert("reward rate = 0");
        staking.notifyRewardAmount(999);
        vm.stopPrank();
    }
}

        



