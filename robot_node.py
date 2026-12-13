import rclpy
from rclpy.node import Node
import yaml


def main():
    config = yaml.safe_load("robot_mode: simulation\nmax_speed: 0.5\n")
    rclpy.init()
    node = Node('supply_chain_demo')
    node.get_logger().info(f"Supply chain demo active | config={config}")
    node.destroy_node()
    rclpy.shutdown()


if __name__ == '__main__':
    main()
